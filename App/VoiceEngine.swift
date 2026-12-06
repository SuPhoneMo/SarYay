// VoiceEngine.swift  (app target only)
// Keeps the microphone ready in the background so the keyboard can use voice without opening
// the app each time. iOS shows an orange dot while this is on.
//
// How voice works (tap to start, tap to stop):
//   🎤 on the keyboard → "start" → this app records what you say
//   🎤 again (or Done) → "stop"  → the text is typed in one go
//     • English: Apple's own speech recognition on the iPhone (fast, no internet wait);
//                Gemini is used only if Apple's can't do it.
//     • Burmese: the original method that works best — each spoken phrase (cut at your pauses,
//                silence removed) goes to Gemini and is typed as soon as you pause.
//
// Why the mic stays open: iOS lets an app keep using the mic in the background only if it
// started in the foreground. So the app starts the mic once and ignores the sound until "start".

import AVFoundation
import Combine
import Speech

final class VoiceEngine: ObservableObject {
    static let shared = VoiceEngine()

    @Published private(set) var isOn = false
    @Published private(set) var status = "Off"
    @Published private(set) var level: Float = 0        // live loudness for the meter (0…1)
    @Published private(set) var micAlive = false        // true only while sound is really arriving
    @Published private(set) var micInfo = ""            // which mic, permission — shown in the app for checking

    // Tuning
    private let idleLimit: TimeInterval = 30 * 60      // turn the mic off after 30 min without use
    private let autoStopSilence: TimeInterval = 20     // forgot to tap stop? ends after this much silence
    private let maxRecording: TimeInterval = 180       // safety limit for one recording
    private let speechLevel: Float = 0.012             // loudness that counts as speech (0…1)
    private let phrasePause: TimeInterval = 0.7        // Burmese: a pause this long ends a phrase → typed
    private let maxPhrase: TimeInterval = 12           // Burmese: very long phrases are sent anyway
    private let bytesPerSecond = 32_000                // 16 kHz × 16-bit mono

    private let engine = AVAudioEngine()
    private let targetFormat = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000, channels: 1, interleaved: true)!
    private var converter: AVAudioConverter?

    // Audio-thread state (guarded by lock)
    private let lock = NSLock()
    private var isListening = false
    private var recording = Data()
    private var startedAt = Date()
    private var lastSpeech = Date()
    private var appleRequest: SFSpeechAudioBufferRecognitionRequest?
    private var lastBufferAt = Date.distantPast        // last time the mic delivered sound
    private var lastMeterAt = Date.distantPast
    // Burmese phrase state
    private var phrase = Data()
    private var inSpeech = false
    private var phraseStart = Date()
    private var sendChain: Task<Void, Never>?

    // Apple speech (English)
    private let appleRecognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    private var appleTask: SFSpeechRecognitionTask?
    private var appleText = ""
    private var appleFinished: ((String) -> Void)?

    private var heartbeat: Timer?
    private var lastUsed = Date()
    private var lastSeq = 0

    private init() {
        DarwinNotifier.shared.observe(VoiceSignal.start) { [weak self] in self?.startListening() }
        DarwinNotifier.shared.observe(VoiceSignal.stop) { [weak self] in self?.stopListening() }
        NotificationCenter.default.addObserver(
            self, selector: #selector(interrupted(_:)),
            name: AVAudioSession.interruptionNotification, object: nil)
        // Headphones, Bluetooth, a call… can silently stop the engine: restart it.
        NotificationCenter.default.addObserver(
            self, selector: #selector(configurationChanged),
            name: .AVAudioEngineConfigurationChange, object: engine)
    }

    /// The mic is really working: engine running AND sound arrived in the last 3 seconds.
    private var isMicWorking: Bool {
        lock.lock(); let last = lastBufferAt; lock.unlock()
        return isOn && engine.isRunning && Date().timeIntervalSince(last) < 3
    }

    @objc private func configurationChanged() {
        DispatchQueue.main.async {
            guard self.isOn else { return }
            self.restartEngine()
        }
    }

    /// "Restart mic" button: always a full restart.
    func restart() {
        heartbeat?.invalidate(); heartbeat = nil
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        isOn = false
        status = "Restarting…"
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.turnOn() }
    }

    private func restartEngine() {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        isOn = false
        startEngine()
    }

    // MARK: On / off

    func turnOn() {
        if isMicWorking { return }
        if isOn { return restartEngine() }      // says "on" but no sound → start it again
        status = "Starting the mic…"
        AVAudioApplication.requestRecordPermission { [weak self] granted in
            DispatchQueue.main.async {
                guard let self else { return }
                guard granted else {
                    self.status = "Microphone not allowed — Settings › SarYay › Microphone"
                    return
                }
                self.startEngine()
                // After the mic works, ask once for Apple speech recognition (fast English).
                // Burmese never needs it; if you say no, English uses Gemini instead.
                if SFSpeechRecognizer.authorizationStatus() == .notDetermined {
                    SFSpeechRecognizer.requestAuthorization { _ in }
                }
            }
        }
    }

    func turnOff() {
        stopListening()
        heartbeat?.invalidate(); heartbeat = nil
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        VoiceBridge.clearHeartbeat()
        isOn = false
        status = "Off"
    }

    private func startEngine() {
        do {
            let session = AVAudioSession.sharedInstance()
            // mixWithOthers: music/videos in other apps keep playing.
            try session.setCategory(.playAndRecord, mode: .default, options: [.mixWithOthers, .defaultToSpeaker])
            try session.setActive(true)
            // Always use the iPhone's own microphone (not AirPods / car / Mac).
            if let builtIn = session.availableInputs?.first(where: { $0.portType == .builtInMic }) {
                try? session.setPreferredInput(builtIn)
            }

            let input = engine.inputNode
            let inputFormat = input.outputFormat(forBus: 0)
            converter = AVAudioConverter(from: inputFormat, to: targetFormat)
            input.removeTap(onBus: 0)
            input.installTap(onBus: 0, bufferSize: 2048, format: inputFormat) { [weak self] buffer, _ in
                self?.handle(buffer, inputRate: inputFormat.sampleRate)
            }
            engine.prepare()
            try engine.start()

            isOn = true
            lock.lock(); lastBufferAt = Date(); lock.unlock()
            status = "Checking the mic…"
            lastUsed = Date()
            startHeartbeat()
        } catch {
            status = "Could not start the mic: \(error.localizedDescription)"
        }
    }

    // MARK: Listening

    private var useApple: Bool {
        VoiceBridge.language == "en"
            && SFSpeechRecognizer.authorizationStatus() == .authorized
            && (appleRecognizer?.isAvailable ?? false)
    }

    private func startListening() {
        guard isOn else { return }
        var request: SFSpeechAudioBufferRecognitionRequest?
        appleText = ""
        appleTask?.cancel(); appleTask = nil
        if useApple, let recognizer = appleRecognizer {
            let r = SFSpeechAudioBufferRecognitionRequest()
            r.shouldReportPartialResults = true
            r.addsPunctuation = true
            if recognizer.supportsOnDeviceRecognition { r.requiresOnDeviceRecognition = true }
            appleTask = recognizer.recognitionTask(with: r) { [weak self] result, error in
                DispatchQueue.main.async {
                    guard let self else { return }
                    if let result { self.appleText = result.bestTranscription.formattedString }
                    if result?.isFinal == true || error != nil {
                        self.appleFinished?(self.appleText)
                        self.appleFinished = nil
                    }
                }
            }
            request = r
        }
        lock.lock()
        recording = Data(); startedAt = Date(); lastSpeech = Date(); isListening = true
        phrase = Data(); inSpeech = false
        appleRequest = request
        lock.unlock()
        lastUsed = Date()
        status = "🔴 Listening…"
    }

    /// Ends listening and types everything that was said.
    private func stopListening() {
        lock.lock()
        let wasListening = isListening
        isListening = false
        let audio = recording
        let request = appleRequest
        let leftover = inSpeech ? phrase : Data()
        recording = Data(); appleRequest = nil
        phrase = Data(); inSpeech = false
        lock.unlock()
        guard wasListening else { return }
        lastUsed = Date()
        status = "✨ Writing…"

        let language = VoiceBridge.language
        if let request {
            // English with Apple: wait (max 2 s) for its final words; Gemini only if Apple got nothing.
            var done = false
            let finish: (String) -> Void = { [weak self] text in
                guard let self, !done else { return }
                done = true
                if text.isEmpty { self.transcribeWithGemini(audio, language: language) } else { self.post(text: text, error: nil, final: true) }
            }
            appleFinished = finish
            request.endAudio()
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
                guard let self else { return }
                self.appleTask?.finish()
                finish(self.appleText)
            }
        } else {
            sendPhrase(leftover, final: true)      // Burmese: last phrase, then done
        }
    }

    /// Burmese: one phrase → Gemini → typed. Phrases go one after another so they stay in order.
    private func sendPhrase(_ audio: Data, final: Bool) {
        let language = VoiceBridge.language
        let previous = sendChain
        sendChain = Task { [weak self] in
            await previous?.value
            guard let self else { return }
            var text: String?, errorMessage: String?
            if audio.count > self.bytesPerSecond / 4 {          // skip blips shorter than ¼ second
                let wav = Self.wav(from: audio)
                if VoiceBridge.pendingCount > 0 {
                    // An earlier phrase is waiting for Retry: keep this one too, so the order stays right.
                    VoiceBridge.savePending(wav: wav, language: language)
                    errorMessage = Self.savedMessage
                } else {
                    do {
                        let result = try await VoiceBridge.transcribe(wav: wav, language: language)
                        text = result.isEmpty ? nil : result
                    } catch {
                        errorMessage = Self.handleFailure(error, wav: wav, language: language)
                    }
                }
            }
            guard text != nil || errorMessage != nil || final else { return }
            await MainActor.run { self.post(text: text, error: errorMessage, final: final) }
        }
    }

    private func transcribeWithGemini(_ audio: Data, language: String) {
        guard audio.count > 32_000 / 4 else { return post(text: nil, error: nil, final: true) }   // less than ¼ second
        Task { [weak self] in
            guard let self else { return }
            var text: String?, errorMessage: String?
            let wav = Self.wav(from: audio)
            do {
                let result = try await VoiceBridge.transcribe(wav: wav, language: language)
                text = result.isEmpty ? nil : result
            } catch {
                errorMessage = Self.handleFailure(error, wav: wav, language: language)
            }
            await MainActor.run { self.post(text: text, error: errorMessage, final: true) }
        }
    }

    private func post(text: String?, error: String?, final: Bool) {
        lastSeq = max(lastSeq + 1, Int(Date().timeIntervalSince1970 * 1000))
        VoiceBridge.appendResult(VoiceResult(seq: lastSeq, text: text, error: error, final: final))
        DarwinNotifier.shared.post(VoiceSignal.result)
        if final { status = isOn ? "Ready ✅" : "Off" }
    }

    /// Runs on the audio thread: keeps the sound (16 kHz mono for Gemini) and feeds Apple's recognizer.
    private func handle(_ buffer: AVAudioPCMBuffer, inputRate: Double) {
        let now0 = Date()
        lock.lock()
        lastBufferAt = now0
        let listening = isListening; let request = appleRequest
        let updateMeter = now0.timeIntervalSince(lastMeterAt) > 0.15
        if updateMeter { lastMeterAt = now0 }
        lock.unlock()
        if updateMeter, let data = buffer.floatChannelData, buffer.frameLength > 0 {
            var sum: Float = 0
            let n = Int(buffer.frameLength)
            for i in 0..<n { sum += data[0][i] * data[0][i] }
            let rms = (sum / Float(n)).squareRoot()
            DispatchQueue.main.async { self.level = min(1, rms * 12) }
        }
        guard listening, let converter else { return }
        request?.append(buffer)

        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * 16_000 / inputRate) + 32
        guard let output = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: capacity) else { return }
        var supplied = false
        var error: NSError?
        converter.convert(to: output, error: &error) { _, inputStatus in
            if supplied { inputStatus.pointee = .noDataNow; return nil }
            supplied = true
            inputStatus.pointee = .haveData
            return buffer
        }
        guard error == nil, let channel = output.int16ChannelData, output.frameLength > 0 else { return }

        let count = Int(output.frameLength)
        var sum: Float = 0
        for i in 0..<count { let v = Float(channel[0][i]) / 32_768; sum += v * v }
        let level = (sum / Float(count)).squareRoot()

        let bytes = Data(bytes: channel[0], count: count * 2)
        let now = Date()
        var finishedPhrase: Data?
        lock.lock()
        if request != nil {
            recording.append(bytes)                         // English: Apple hears it live; kept for fallback
            if level > speechLevel { lastSpeech = now }
        } else {
            // Burmese: cut at pauses, drop silence (Gemini invents words when given long silence)
            phrase.append(bytes)
            if level > speechLevel {
                if !inSpeech { inSpeech = true; phraseStart = now }
                lastSpeech = now
            }
            if inSpeech, now.timeIntervalSince(lastSpeech) > phrasePause || now.timeIntervalSince(phraseStart) > maxPhrase {
                finishedPhrase = phrase
                phrase = Data()
                inSpeech = false
            } else if !inSpeech, phrase.count > bytesPerSecond {
                phrase = Data(phrase.suffix(bytesPerSecond / 3))   // keep only a short lead-in of silence
            }
        }
        let shouldStop = now.timeIntervalSince(lastSpeech) > autoStopSilence
            || now.timeIntervalSince(startedAt) > maxRecording
        lock.unlock()

        if let finishedPhrase { DispatchQueue.main.async { self.sendPhrase(finishedPhrase, final: false) } }
        if shouldStop { DispatchQueue.main.async { self.stopListening() } }
    }

    static let savedMessage = "Weak internet — your voice is saved. Tap Retry."

    /// Internet problems → keep the recording for Retry. Not Pro / no AI consent → just say so.
    private static func handleFailure(_ error: Error, wav: Data, language: String) -> String {
        let code = (error as NSError).code
        if (error as NSError).domain == "Voice", code == 402 || code == 403 || code == 401 {
            return error.localizedDescription
        }
        VoiceBridge.savePending(wav: wav, language: language)
        return savedMessage
    }

    // MARK: Timers

    private func startHeartbeat() {
        heartbeat?.invalidate()
        VoiceBridge.writeHeartbeat()
        heartbeat = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.lock.lock(); let listening = self.isListening; self.lock.unlock()
            if listening { self.lastUsed = Date() }
            if Date().timeIntervalSince(self.lastUsed) > self.idleLimit {
                self.turnOff()          // save battery after a long break
                return
            }
            let working = self.isMicWorking
            self.micAlive = working
            let s = AVAudioSession.sharedInstance()
            let input = s.currentRoute.inputs.first?.portName ?? "none"
            let permission: String
            switch AVAudioApplication.shared.recordPermission {
            case .granted: permission = "allowed"
            case .denied: permission = "NOT allowed"
            default: permission = "not asked"
            }
            self.micInfo = "Mic: \(input) · permission: \(permission) · other audio: \(s.isOtherAudioPlaying ? "yes" : "no")"
            if working {
                VoiceBridge.writeHeartbeat()     // the keyboard only trusts this when sound really arrives
                if !listening { self.status = "Ready ✅ Go back with ◀ at the top-left" }
            } else {
                VoiceBridge.clearHeartbeat()     // keyboard will open the app to restart the mic
                self.status = "⚠️ The mic stopped. Tap Turn voice on again."
                self.isOn = false
            }
        }
    }

    /// A phone call or Siri takes the mic: turn off; the keyboard will reopen the app next time.
    @objc private func interrupted(_ note: Notification) {
        guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              AVAudioSession.InterruptionType(rawValue: raw) == .began else { return }
        DispatchQueue.main.async { self.turnOff() }
    }

    // MARK: WAV

    private static func wav(from pcm: Data, sampleRate: Int = 16_000) -> Data {
        var data = Data()
        func append<T: FixedWidthInteger>(_ value: T) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        data.append(contentsOf: Array("RIFF".utf8)); append(UInt32(36 + pcm.count))
        data.append(contentsOf: Array("WAVE".utf8))
        data.append(contentsOf: Array("fmt ".utf8)); append(UInt32(16)); append(UInt16(1)); append(UInt16(1))
        append(UInt32(sampleRate)); append(UInt32(sampleRate * 2)); append(UInt16(2)); append(UInt16(16))
        data.append(contentsOf: Array("data".utf8)); append(UInt32(pcm.count))
        data.append(pcm)
        return data
    }
}
