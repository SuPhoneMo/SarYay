// Account.swift  (app + both keyboards)
// AI consent and request authorisation, shared through the App Group.

import Foundation

enum Account {
    private static let defaults = UserDefaults(suiteName: Config.appGroup) ?? .standard

    /// True after the user agreed that text / voice may be sent to Google Gemini.
    static var aiConsent: Bool {
        get { defaults.bool(forKey: "account.aiConsent") }
        set { defaults.set(newValue, forKey: "account.aiConsent") }
    }

    /// Adds the server password (APP_TOKEN, see Config.swift) to a request.
    static func authorize(_ request: inout URLRequest) {
        request.setValue(Config.appToken, forHTTPHeaderField: "x-app-token")
    }
}
