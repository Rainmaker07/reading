import Foundation
import Security
import ConstellateCore

/// The Anthropic API key, kept in the iPhone's Keychain (never in the repo or the library).
enum AnthropicKey {
    private static let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "app.constellate.anthropic",
        kSecAttrAccount as String: "api-key"
    ]

    static var value: String? {
        var request = query
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(request as CFDictionary, &out) == errSecSuccess,
              let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static var isSet: Bool { value?.isEmpty == false }

    static func save(_ raw: String) {
        remove()
        let key = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        var item = query
        item[kSecValueData as String] = Data(key.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(item as CFDictionary, nil)
    }

    static func remove() {
        SecItemDelete(query as CFDictionary)
    }
}

/// The Claude models the app can use for tagging, from cheapest to best.
enum ClaudeModel: String, CaseIterable, Identifiable {
    case haiku = "claude-haiku-5-5"
    case sonnet = "claude-sonnet-5-5"
    case opus = "claude-opus-5-5"

    var id: String { rawValue }

    static let storageKey = "claudeModel"

    static var current: ClaudeModel {
        ClaudeModel(rawValue: UserDefaults.standard.string(forKey: storageKey) ?? "") ?? .opus
    }

    var title: String {
        switch self {
        case .haiku: return "Haiku 5.5 · cheapest"
        case .sonnet: return "Sonnet 5.5 · balanced"
        case .opus: return "Opus 5.5 · best"
        }
    }

    /// A rough guide only, from list prices and about 2,000 tokens in and out per book.
    var costNote: String {
        switch self {
        case .haiku: return "about $0.05 per 100 books"
        case .sonnet: return "about $1 per 100 books"
        case .opus: return "about $2 per 100 books"
        }
    }

    /// Server-side fallback is offered on Opus and Sonnet; Haiku has none.
    var supportsFallbacks: Bool { self != .haiku }
}

/// Asks Claude which tags fit a book. Raw HTTPS, since there is no Swift SDK.
struct ClaudeClient {
    enum Failure: Error { case noKey, rejected, busy, unreachable, refused, unreadable }

    func tags(
        title: String, authors: [String], year: Int?, summary: String?, subjects: [String], readerTags: [String]
    ) async throws -> [TagSuggestion] {
        guard let key = AnthropicKey.value, !key.isEmpty else { throw Failure.noKey }
        let model = ClaudeModel.current
        let prompt = ClaudeTagging.userPrompt(
            title: title, authors: authors, year: year, summary: summary, subjects: subjects, readerTags: readerTags
        )

        // The first try asks for the safety fallback; if the API doesn't take that, retry plainly.
        do {
            return try await send(prompt: prompt, model: model, key: key, withFallbacks: model.supportsFallbacks)
        } catch Failure.unreadable where model.supportsFallbacks {
            return try await send(prompt: prompt, model: model, key: key, withFallbacks: false)
        }
    }

    private func send(prompt: String, model: ClaudeModel, key: String, withFallbacks: Bool) async throws -> [TagSuggestion] {
        var request = URLRequest(url: ClaudeTagging.endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 120
        request.setValue(key, forHTTPHeaderField: "x-api-key")
        request.setValue(ClaudeTagging.apiVersion, forHTTPHeaderField: "anthropic-version")
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        if withFallbacks { request.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta") }
        request.httpBody = ClaudeTagging.requestBody(model: model.rawValue, prompt: prompt, withFallbacks: withFallbacks)

        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse else { throw Failure.unreachable }
        switch http.statusCode {
        case 200:
            guard let result = ClaudeTagging.parse(data) else { throw Failure.unreadable }
            if result.refused { throw Failure.refused }
            return result.suggestions
        case 401, 403: throw Failure.rejected
        case 429, 529, 500, 502, 503: throw Failure.busy
        case 400: throw Failure.unreadable
        default: throw Failure.unreachable
        }
    }
}
