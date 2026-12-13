import Foundation
import ConstellateCore

struct OpenLibraryClient {
    var session: URLSession = .shared

    /// Searches by ISBN when the text looks like one, otherwise by title or author.
    func search(_ text: String) async throws -> [OpenLibraryDoc] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let digits = trimmed.filter { $0.isNumber || $0 == "X" || $0 == "x" }
        let looksLikeISBN = (digits.count == 10 || digits.count == 13) && trimmed.count <= 17
            && trimmed.allSatisfy { $0.isNumber || $0 == "-" || $0 == " " || $0 == "X" || $0 == "x" }
        let url = looksLikeISBN ? OpenLibrary.searchURL(isbn: digits) : OpenLibrary.searchURL(query: trimmed)
        return try await fetch(url)
    }

    func search(subjects: [String]) async throws -> [OpenLibraryDoc] {
        try await fetch(OpenLibrary.searchURL(subjects: subjects))
    }

    private func fetch(_ url: URL) async throws -> [OpenLibraryDoc] {
        var request = URLRequest(url: url)
        request.setValue("Constellate/0.1 (personal reading app)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return try JSONDecoder().decode(OpenLibrarySearchResponse.self, from: data).docs
    }
}

enum LoadState: Equatable {
    case idle
    case loading
    case loaded
    case failed(String)
}
