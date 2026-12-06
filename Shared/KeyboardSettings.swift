// KeyboardSettings.swift
// The usual keyboard settings, shared by the app (Settings tab) and the keyboard.
// Add this file to BOTH targets.

import Foundation

enum KeyboardSettings {
    private static let defaults = UserDefaults(suiteName: Config.appGroup) ?? .standard

    private static func flag(_ key: String) -> Bool {
        defaults.object(forKey: key) as? Bool ?? true      // everything is on by default, like iPhone
    }

    static var autoCapitalization: Bool {
        get { flag("settings.autoCapitalization") }
        set { defaults.set(newValue, forKey: "settings.autoCapitalization") }
    }
    static var autoCorrection: Bool {
        get { flag("settings.autoCorrection") }
        set { defaults.set(newValue, forKey: "settings.autoCorrection") }
    }
    static var predictive: Bool {
        get { flag("settings.predictive") }
        set { defaults.set(newValue, forKey: "settings.predictive") }
    }
    static var capsLock: Bool {
        get { flag("settings.capsLock") }
        set { defaults.set(newValue, forKey: "settings.capsLock") }
    }
    /// 🎤 opens the SarYay app by itself to start the mic. Handy, but not allowed for App Store keyboards
    /// (guideline 4.4.1) — turn this off (default false) in the App Store build.
    static var quickVoiceStart: Bool {
        get { flag("settings.quickVoiceStart") }
        set { defaults.set(newValue, forKey: "settings.quickVoiceStart") }
    }
    static var swipeTyping: Bool {
        get { flag("settings.swipeTyping") }
        set { defaults.set(newValue, forKey: "settings.swipeTyping") }
    }
    static var keySound: Bool {
        get { flag("settings.keySound") }
        set { defaults.set(newValue, forKey: "settings.keySound") }
    }
    static var keyHaptic: Bool {
        get { flag("settings.keyHaptic") }
        set { defaults.set(newValue, forKey: "settings.keyHaptic") }
    }
    static var periodShortcut: Bool {
        get { flag("settings.periodShortcut") }
        set { defaults.set(newValue, forKey: "settings.periodShortcut") }
    }
}
