// VoiceBridge.swift
// How the keyboard and the app talk to each other for voice typing.
// Add this file to BOTH targets.
//
//  Keyboard 🎤 ──"start"──▶ App (already listening in the background)
//  App hears a phrase, you pause → Gemini → "result" ──▶ Keyboard types that phrase
//  …repeats for every phrase… until 🎤 is tapped again or you stay quiet for a while
//  Last result has final = true → keyboard goes back to normal
//
// Signals use Darwin notifications (they reach another process instantly but carry no data).
// The data itself (language, heartbeat, result) lives in small files in the App Group folder.

import Foundation

enum VoiceSignal {
    static let start = "saryay.voice.start"
    static let stop = "saryay.voice.stop"
    static let result = "saryay.voice.result"
}

struct VoiceResult: Codable {
    let seq: Int            // increasing number, so the keyboard types each phrase once, in order
    let text: String?
    let error: String?
    let final: Bool         // true when listening has ended
    var phrase: Int? = nil  // which spoken phrase this text belongs to
    var partial: Bool? = nil // true = "so far" text while you're still speaking (will be updated)
}

enum VoiceBridge {
    static let openAppURL = URL(string: "burmeseai://voice")!

    private static var folder: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: Config.appGroup)
    }

    private static func file(_ name: String) -> URL? { folder?.appendingPathComponent(name) }

    // MARK: Heartbeat — the app writes this every 2 s while voice is on.

    static func writeHeartbeat() {
        guard let url = file("voice-heartbeat") else { return }
        try? String(Date().timeIntervalSince1970).write(to: url, atomically: true, encoding: .utf8)
    }

    static func clearHeartbeat() {
        guard let url = file("voice-heartbeat") else { return }
        try? FileManager.default.removeItem(at: url)
    }

    /// True when the app is awake and listening, so the keyboard can record without opening it.
    static var isAppReady: Bool {
        guard let url = file("voice-heartbeat"),
              let text = try? String(contentsOf: url, encoding: .utf8),
              let time = Double(text) else { return false }
        return Date().timeIntervalSince1970 - time < 6
    }

    // MARK: Language for the next recording ("en" or "my")

    static func setLanguage(_ code: String) {
        guard let url = file("voice-language") else { return }
        try? code.write(to: url, atomically: true, encoding: .utf8)
    }

    static var language: String {
        guard let url = file("voice-language"),
              let code = try? String(contentsOf: url, encoding: .utf8) else { return "my" }
        return code
    }

    // MARK: Results (the last 30 phrases)

    static func appendResult(_ result: VoiceResult) {
        guard let url = file("voice-results.json") else { return }
        var list = readResults()
        list.append(result)
        if let data = try? JSONEncoder().encode(Array(list.suffix(30))) {
            try? data.write(to: url, options: .atomic)
        }
    }

    static func readResults() -> [VoiceResult] {
        guard let url = file("voice-results.json"),
              let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([VoiceResult].self, from: data)) ?? []
    }

    // MARK: Saved recordings (when the internet failed) — never lose what you said

    private static var pendingFolder: URL? {
        guard let url = folder?.appendingPathComponent("voice-pending", isDirectory: true) else { return nil }
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
    private static let sharedDefaults = UserDefaults(suiteName: Config.appGroup)

    /// Number of saved recordings waiting for Retry (cheap to read on every key).
    static var pendingCount: Int { sharedDefaults?.integer(forKey: "voice.pendingCount") ?? 0 }

    static func savePending(wav: Data, language: String) {
        guard let dir = pendingFolder else { return }
        let name = "\(Int(Date().timeIntervalSince1970 * 1000))-\(language).wav"
        try? wav.write(to: dir.appendingPathComponent(name), options: .atomic)
        refreshPendingCount()
    }

    /// Oldest first, so retried text comes out in the order you said it.
    static func pendingRecordings() -> [(url: URL, language: String)] {
        guard let dir = pendingFolder,
              let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
        else { return [] }
        return files.filter { $0.pathExtension == "wav" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
            .map { url in
                let lang = url.deletingPathExtension().lastPathComponent.split(separator: "-").last.map(String.init) ?? "my"
                return (url, lang)
            }
    }

    static func removePending(_ url: URL) {
        try? FileManager.default.removeItem(at: url)
        refreshPendingCount()
    }

    static func removeAllPending() {
        pendingRecordings().forEach { try? FileManager.default.removeItem(at: $0.url) }
        refreshPendingCount()
    }

    private static func refreshPendingCount() {
        sharedDefaults?.set(pendingRecordings().count, forKey: "voice.pendingCount")
    }

    // MARK: Transcription

    /// Tries up to 3 times (weak internet), then throws.
    static func transcribe(wav: Data, language: String) async throws -> String {
        var lastError: Error?
        for attempt in 0..<3 {
            do {
                return try await transcribeOnce(wav: wav, language: language)
            } catch let error as NSError where error.domain == "Voice" && (error.code == 401 || error.code == 402 || error.code == 403) {
                throw error                                   // wrong password / not Pro: retrying won't help
            } catch {
                lastError = error
                if attempt < 2 { try? await Task.sleep(nanoseconds: UInt64(attempt + 1) * 1_000_000_000) }
            }
        }
        throw lastError ?? NSError(domain: "Voice", code: -1)
    }

    private static func transcribeOnce(wav: Data, language: String) async throws -> String {
        guard Account.aiConsent else {      // Gemini voice only after the user agreed
            throw NSError(domain: "Voice", code: 403, userInfo: [NSLocalizedDescriptionKey: "Turn on AI in the SarYay app › Settings › AI features"])
        }
        var request = URLRequest(url: Config.endpoint, timeoutInterval: 25)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        Account.authorize(&request)
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "task": "transcribe",
            "lang": language,
            "audio": wav.base64EncodedString(),
            "mimeType": "audio/wav",
        ])

        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? -1
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        if status == 401 { throw NSError(domain: "Voice", code: 401, userInfo: [NSLocalizedDescriptionKey: "Password mismatch (APP_TOKEN)"]) }
        guard status == 200, let text = json?["result"] as? String else {
            let message = json?["error"] as? String ?? "Server error \(status)"
            throw NSError(domain: "Voice", code: status, userInfo: [NSLocalizedDescriptionKey: message])
        }
        return text
    }
}

/// Small wrapper around Darwin notifications (cross-process signals).
final class DarwinNotifier {
    static let shared = DarwinNotifier()
    private var handlers: [String: () -> Void] = [:]
    private let center = CFNotificationCenterGetDarwinNotifyCenter()

    func post(_ name: String) {
        CFNotificationCenterPostNotification(center, CFNotificationName(name as CFString), nil, nil, true)
    }

    /// One handler per name; observing again replaces the old handler.
    func observe(_ name: String, handler: @escaping () -> Void) {
        let isNew = handlers[name] == nil
        handlers[name] = handler
        guard isNew else { return }
        CFNotificationCenterAddObserver(
            center,
            Unmanaged.passUnretained(self).toOpaque(),
            { _, observer, cfName, _, _ in
                guard let observer, let cfName else { return }
                let notifier = Unmanaged<DarwinNotifier>.fromOpaque(observer).takeUnretainedValue()
                let key = cfName.rawValue as String
                DispatchQueue.main.async { notifier.handlers[key]?() }
            },
            name as CFString,
            nil,
            .deliverImmediately
        )
    }
}
