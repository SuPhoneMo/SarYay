// AIClient.swift
// Talks to your Supabase function (su-write). The Gemini key never ships inside the app.

import Foundation

enum AITask: String, CaseIterable {
    case improve, rewrite, professional, shorten, translate
    case grammar        // automatic check when text is selected (not shown as a button)

    /// The buttons shown under ✨.
    static var buttons: [AITask] { [.improve, .rewrite, .professional, .shorten, .translate] }

    var title: String {
        switch self {
        case .improve: return "Improve"
        case .rewrite: return "Rewrite"
        case .professional: return "Professional"
        case .shorten: return "Shorten"
        case .translate: return "Translate"
        case .grammar: return "Grammar"
        }
    }

    var symbol: String {
        switch self {
        case .improve: return "wand.and.stars"
        case .rewrite: return "arrow.triangle.2.circlepath"
        case .professional: return "briefcase"
        case .shorten: return "scissors"
        case .translate: return "character.bubble"
        case .grammar: return "checkmark.circle"
        }
    }
}

enum AIError: LocalizedError {
    case wrongToken, server(String), noConnection, noConsent

    var errorDescription: String? {
        switch self {
        case .wrongToken: return "Password mismatch — check appToken in Config.swift"
        case .server(let message): return message
        case .noConnection: return "No connection — check internet and Allow Full Access"
        case .noConsent: return "Turn on AI in the SarYay app › Settings › AI features"
        }
    }
}

final class AIClient {
    private struct Reply: Decodable {
        let result: String?
        let suggestions: [String]?
        let error: String?
    }

    private let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral   // nothing typed is cached on disk
        config.timeoutIntervalForRequest = 30
        return URLSession(configuration: config)
    }()

    /// Improve / Rewrite / Professional / Shorten / Translate.
    func run(_ task: AITask, text: String) async throws -> String {
        let reply = try await post(["task": task.rawValue, "text": text])
        guard let result = reply.result, !result.isEmpty else {
            throw AIError.server(reply.error ?? "Empty reply")
        }
        return result
    }

    /// Burmese continuations for the text before the cursor.
    func suggest(context: String) async throws -> [String] {
        let reply = try await post(["task": "suggest", "text": context], timeout: 6)
        return reply.suggestions ?? []
    }

    private func post(_ body: [String: String], timeout: TimeInterval = 30) async throws -> Reply {
        guard Account.aiConsent else { throw AIError.noConsent }     // nothing leaves the phone without consent
        var request = URLRequest(url: Config.endpoint, timeoutInterval: timeout)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        Account.authorize(&request)
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let data: Data, response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw AIError.noConnection
        }

        let status = (response as? HTTPURLResponse)?.statusCode ?? -1
        if status == 401 { throw AIError.wrongToken }
        let reply = (try? JSONDecoder().decode(Reply.self, from: data)) ?? Reply(result: nil, suggestions: nil, error: nil)
        guard status == 200 else { throw AIError.server(reply.error ?? "Server error \(status)") }
        return reply
    }
}
