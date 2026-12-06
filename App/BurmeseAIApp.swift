// BurmeseAIApp.swift
// The container app: setup steps, a place to try the keyboard, and the clipboard editor
// (edit, delete, reorder saved items — the keyboard can't type into its own list).

import SwiftUI

@main
struct BurmeseAIApp: App {
    @State private var tab = 0
    // Ask once (first launch) whether AI features may send text/voice to Google Gemini.
    @State private var askConsent = !UserDefaults.standard.bool(forKey: "consentAsked")

    var body: some Scene {
        WindowGroup {
            TabView(selection: $tab) {
                VoiceView()
                    .tabItem { Label("Voice", systemImage: "mic") }
                    .tag(0)
                SetupView()
                    .tabItem { Label("Setup", systemImage: "keyboard") }
                    .tag(1)
                ClipboardEditorView()
                    .tabItem { Label("Clipboard", systemImage: "doc.on.clipboard") }
                    .tag(2)
                SettingsView()
                    .tabItem { Label("Settings", systemImage: "gearshape") }
                    .tag(3)
            }
            .sheet(isPresented: $askConsent) {
                AIConsentView {
                    UserDefaults.standard.set(true, forKey: "consentAsked")
                    askConsent = false
                }
                .interactiveDismissDisabled()
            }
            // The keyboard's 🎤 opens burmeseai://voice → turn the mic on, then the user goes back.
            .onOpenURL { url in
                if url.host == "voice" {
                    tab = 0
                    VoiceEngine.shared.turnOn()
                }
            }
        }
    }
}

struct VoiceView: View {
    @ObservedObject private var voice = VoiceEngine.shared

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                Image(systemName: voice.isOn ? "mic.circle.fill" : "mic.slash.circle")
                    .font(.system(size: 96))
                    .foregroundStyle(voice.isOn ? .green : .secondary)

                Text(voice.status)
                    .font(.title3)
                    .multilineTextAlignment(.center)

                if voice.isOn {
                    // Live sound meter: if this moves when you talk, the mic really works.
                    VStack(spacing: 6) {
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.secondary.opacity(0.2))
                                Capsule().fill(voice.micAlive ? Color.green : Color.orange)
                                    .frame(width: max(8, geo.size.width * CGFloat(voice.level)))
                                    .animation(.linear(duration: 0.15), value: voice.level)
                            }
                        }
                        .frame(height: 10)
                        Text(voice.micAlive ? "Talk — this bar should move" : "Waiting for sound from the mic…")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(voice.micInfo)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: 260)
                }

                if voice.isOn {
                    Text("Go back to your app (◀ at the top-left) and tap 🎤 on the keyboard. Speak — each phrase is typed when you pause.\nThe orange dot means the mic is ready. It turns off by itself after 30 minutes without use.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button("Restart mic") { voice.restart() }
                        .buttonStyle(.bordered)
                    Button("Turn voice off", role: .destructive) { voice.turnOff() }
                        .buttonStyle(.bordered)
                } else {
                    Button("Turn voice on") { voice.turnOn() }
                        .buttonStyle(.borderedProminent)
                }
            }
            .padding(32)
            .navigationTitle("Voice")
        }
    }
}

struct SetupView: View {
    @State private var tryText = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Turn on the keyboard") {
                    Label("Settings › General › Keyboard › Keyboards", systemImage: "1.circle")
                    Label("Add New Keyboard… › SarYay › turn on both: English and မြန်မာ", systemImage: "2.circle")
                    Label("Tap each one › turn on Allow Full Access", systemImage: "3.circle")
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    }
                }
                Section("Try it here") {
                    TextField("Tap, then hold 🌐 and pick SarYay", text: $tryText, axis: .vertical)
                        .lineLimit(3...8)
                }
                Section("How to use") {
                    Label("✨ shows Improve, Rewrite, Professional, Shorten, Translate", systemImage: "sparkles")
                    Label("Select text first for the most exact result", systemImage: "selection.pin.in.out")
                    Label("Undo appears after each AI change", systemImage: "arrow.uturn.backward")
                    Label("📋 saves what you copy — tap to paste", systemImage: "doc.on.clipboard")
                    Label("iPhone's 🌐 key switches English ⇄ မြန်မာ", systemImage: "globe")
                }
            }
            .navigationTitle("SarYay")
        }
    }
}

struct ClipboardEditorView: View {
    @State private var items: [String] = []

    var body: some View {
        NavigationStack {
            List {
                ForEach(items.indices, id: \.self) { index in
                    NavigationLink {
                        ClipboardItemEditor(text: items[index]) { newText in
                            ClipboardStore.shared.update(at: index, text: newText)
                            reload()
                        }
                    } label: {
                        Text(items[index]).lineLimit(3)
                    }
                }
                .onDelete { offsets in
                    offsets.sorted(by: >).forEach { ClipboardStore.shared.remove(at: $0) }
                    reload()
                }
                .onMove { source, destination in
                    guard let from = source.first else { return }
                    // SwiftUI's destination counts the moved row; convert to "index after removal".
                    ClipboardStore.shared.move(from: from, to: destination > from ? destination - 1 : destination)
                    reload()
                }
            }
            .overlay {
                if items.isEmpty {
                    Text("Nothing saved yet.\nCopy text, then open the SarYay keyboard.")
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Clipboard")
            .toolbar { EditButton() }
            .onAppear(perform: reload)
        }
    }

    private func reload() { items = ClipboardStore.shared.items }
}

struct ClipboardItemEditor: View {
    @State var text: String
    let onSave: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        TextEditor(text: $text)
            .padding()
            .navigationTitle("Edit")
            .toolbar {
                Button("Save") {
                    onSave(text)
                    dismiss()
                }
            }
    }
}

/// The usual keyboard settings. Changes apply the next time the keyboard opens.
struct SettingsView: View {
    @State private var autoCapitalization = KeyboardSettings.autoCapitalization
    @State private var autoCorrection = KeyboardSettings.autoCorrection
    @State private var predictive = KeyboardSettings.predictive
    @State private var capsLock = KeyboardSettings.capsLock
    @State private var periodShortcut = KeyboardSettings.periodShortcut
    @State private var keySound = KeyboardSettings.keySound
    @State private var swipeTyping = KeyboardSettings.swipeTyping
    @State private var keyHaptic = KeyboardSettings.keyHaptic
    @State private var aiConsent = Account.aiConsent
    @State private var quickVoice = KeyboardSettings.quickVoiceStart

    var body: some View {
        NavigationStack {
            Form {
                Section(header: Text("AI features"),
                        footer: Text("When on, ✨ tools, grammar check, Burmese smart words and Burmese voice send the text or recording you use to Google Gemini. Nothing is sent while you just type.")) {
                    Toggle("Allow AI (Google Gemini)", isOn: $aiConsent)
                        .onChange(of: aiConsent) { _, v in Account.aiConsent = v }
                }
                Section(footer: Text("On: tapping 🎤 opens SarYay by itself when the mic is off. Off: you turn voice on in the Voice tab first.")) {
                    Toggle("Quick Voice Start", isOn: $quickVoice)
                        .onChange(of: quickVoice) { _, v in KeyboardSettings.quickVoiceStart = v }
                }
                Section(footer: Text("English keyboard. Changes apply the next time the keyboard opens.")) {
                    Toggle("Auto-Capitalization", isOn: $autoCapitalization)
                        .onChange(of: autoCapitalization) { _, v in KeyboardSettings.autoCapitalization = v }
                    Toggle("Auto-Correction", isOn: $autoCorrection)
                        .onChange(of: autoCorrection) { _, v in KeyboardSettings.autoCorrection = v }
                    Toggle("Predictive Text", isOn: $predictive)
                        .onChange(of: predictive) { _, v in KeyboardSettings.predictive = v }
                    Toggle("Enable Caps Lock", isOn: $capsLock)
                        .onChange(of: capsLock) { _, v in KeyboardSettings.capsLock = v }
                    Toggle("\u{201C}.\u{201D} Shortcut", isOn: $periodShortcut)
                        .onChange(of: periodShortcut) { _, v in KeyboardSettings.periodShortcut = v }
                }
                Section(footer: Text("English: slide your finger across the letters to type a word.")) {
                    Toggle("Slide to Type", isOn: $swipeTyping)
                        .onChange(of: swipeTyping) { _, v in KeyboardSettings.swipeTyping = v }
                }
                Section(header: Text("Key feedback"), footer: Text("Sound follows your iPhone's silent switch. Haptics need Allow Full Access.")) {
                    Toggle("Click Sound", isOn: $keySound)
                        .onChange(of: keySound) { _, v in KeyboardSettings.keySound = v }
                    Toggle("Haptic Tap", isOn: $keyHaptic)
                        .onChange(of: keyHaptic) { _, v in KeyboardSettings.keyHaptic = v }
                }
            }
            .navigationTitle("Settings")
        }
    }
}
