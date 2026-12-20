import Foundation
import Security
import ConstellateCore

/// The Hardcover API token, kept in the iPhone's Keychain (never in the repo or the library).
enum HardcoverToken {
    private static let service = "app.constellate.hardcover"
    private static let account = "api-token"

    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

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
        // People often paste the whole "Bearer eyJ…" line; keep just the token.
        var token = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if token.lowercased().hasPrefix("bearer ") { token = String(token.dropFirst(7)) }
        remove()
        guard !token.isEmpty else { return }
        var item = query
        item[kSecValueData as String] = Data(token.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(item as CFDictionary, nil)
    }

    static func remove() {
        SecItemDelete(query as CFDictionary)
    }
}

/// Fetches what readers tagged a book with. Needs the user's own (free) Hardcover token.
struct HardcoverClient {
    enum Failure: Error { case noToken, rejected, unreachable }

    func tags(title: String, author: String?) async throws -> HardcoverBook? {
        guard let token = HardcoverToken.value, !token.isEmpty else { throw Failure.noToken }
        var request = URLRequest(url: HardcoverBook.endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("Constellate/1.0 (personal book tracker)", forHTTPHeaderField: "User-Agent")
        request.httpBody = HardcoverBook.searchBody(title: title, author: author)
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse else { throw Failure.unreachable }
        if http.statusCode == 401 || http.statusCode == 403 { throw Failure.rejected }
        guard http.statusCode == 200 else { throw Failure.unreachable }
        return HardcoverBook.parseSearch(data, title: title)
    }
}
