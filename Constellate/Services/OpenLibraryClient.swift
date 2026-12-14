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
        return try await fetchDocs(url)
    }

    func search(subjects: [String]) async throws -> [OpenLibraryDoc] {
        try await fetchDocs(OpenLibrary.searchURL(subjects: subjects))
    }

    /// The best match for a book we only know by title and author.
    func findWork(title: String, authors: [String]) async throws -> OpenLibraryDoc? {
        let query = ([title] + authors.prefix(1)).joined(separator: " ")
        let docs = try await fetchDocs(OpenLibrary.searchURL(query: query, limit: 5))
        let wanted = title.lowercased()
        return docs.first { $0.title.lowercased() == wanted } ?? docs.first
    }

    /// The description and subjects for a work.
    func work(forKey key: String) async throws -> OpenLibraryWork {
        guard let url = OpenLibrary.workURL(key: key) else { throw URLError(.badURL) }
        return try JSONDecoder().decode(OpenLibraryWork.self, from: try await data(from: url))
    }

    private func fetchDocs(_ url: URL) async throws -> [OpenLibraryDoc] {
        try JSONDecoder().decode(OpenLibrarySearchResponse.self, from: try await data(from: url)).docs
    }

    private func data(from url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.setValue("Constellate/0.1 (personal reading app)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return data
    }
}

enum LoadState: Equatable {
    case idle
    case loading
    case loaded
    case failed(String)
}
