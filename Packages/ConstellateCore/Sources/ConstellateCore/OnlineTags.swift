import Foundation

/// A book's description and categories from Google Books, used when Open Library has none.
public struct GoogleBooksInfo: Sendable, Equatable {
    public let description: String?
    public let categories: [String]

    public static func url(isbn: String?, title: String, author: String?) -> URL? {
        var query: String
        if let isbn = isbn?.filter({ $0.isNumber || $0 == "X" }), isbn.count >= 10 {
            query = "isbn:\(isbn)"
        } else {
            query = "intitle:\(title)"
            if let author, !author.isEmpty { query += " inauthor:\(author)" }
        }
        var parts = URLComponents(string: "https://www.googleapis.com/books/v1/volumes")
        parts?.queryItems = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "maxResults", value: "3"),
            URLQueryItem(name: "printType", value: "books"),
            URLQueryItem(name: "fields", value: "items(volumeInfo(title,description,categories))")
        ]
        return parts?.url
    }

    /// The first volume that has a description (or categories) and a matching title.
    public static func parse(_ data: Data, title: String) -> GoogleBooksInfo? {
        struct Response: Decodable {
            struct Item: Decodable {
                struct Info: Decodable {
                    let title: String?
                    let description: String?
                    let categories: [String]?
                }
                let volumeInfo: Info?
            }
            let items: [Item]?
        }
        guard let response = try? JSONDecoder().decode(Response.self, from: data) else { return nil }
        let wanted = CoverSources.normalized(title)
        for item in response.items ?? [] {
            guard let info = item.volumeInfo else { continue }
            let found = CoverSources.normalized(info.title ?? "")
            guard !found.isEmpty, found.contains(wanted) || wanted.contains(found) else { continue }
            let text = info.description?.trimmingCharacters(in: .whitespacesAndNewlines)
            let categories = (info.categories ?? []).flatMap { $0.components(separatedBy: "/") }
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            if (text ?? "").isEmpty && categories.isEmpty { continue }
            return GoogleBooksInfo(description: (text ?? "").isEmpty ? nil : text, categories: categories)
        }
        return nil
    }
}

/// What Hardcover readers have tagged a book with.
public struct HardcoverBook: Sendable, Equatable {
    public var id: Int?
    public var genres: [String]
    public var moods: [String]
    public var tags: [String]
    public var contentWarnings: [String]

    public var isEmpty: Bool { genres.isEmpty && moods.isEmpty && tags.isEmpty && contentWarnings.isEmpty }

    public static let endpoint = URL(string: "https://api.hardcover.app/v1/graphql")!

    public static func searchBody(title: String, author: String?) -> Data? {
        let text = [title, author].compactMap { $0 }.joined(separator: " ")
        let query = #"query($q: String!) { search(query: $q, query_type: "Book", per_page: 3, page: 1) { results } }"#
        return try? JSONSerialization.data(withJSONObject: ["query": query, "variables": ["q": text]])
    }

    /// Reads a search response. `results` may arrive as an object or as a JSON string, and the
    /// fields may be missing, so everything here is optional and a bad shape just gives nil.
    public static func parseSearch(_ data: Data, title: String) -> HardcoverBook? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let search = (root["data"] as? [String: Any])?["search"] as? [String: Any] else { return nil }
        var results: Any? = search["results"]
        if let text = results as? String, let raw = text.data(using: .utf8) {
            results = try? JSONSerialization.jsonObject(with: raw)
        }
        guard let object = results as? [String: Any], let hits = object["hits"] as? [[String: Any]] else { return nil }
        let wanted = CoverSources.normalized(title)
        for hit in hits {
            guard let doc = hit["document"] as? [String: Any] else { continue }
            let name = CoverSources.normalized((doc["title"] as? String) ?? "")
            guard !name.isEmpty, name.contains(wanted) || wanted.contains(name) else { continue }
            let book = HardcoverBook(
                id: (doc["id"] as? Int) ?? Int((doc["id"] as? String) ?? ""),
                genres: strings(doc["genres"]),
                moods: strings(doc["moods"]),
                tags: strings(doc["tags"]),
                contentWarnings: strings(doc["content_warnings"])
            )
            if !book.isEmpty { return book }
        }
        return nil
    }

    private static func strings(_ value: Any?) -> [String] {
        (value as? [Any] ?? []).compactMap { item in
            if let text = item as? String { return text }
            if let dict = item as? [String: Any] { return (dict["tag"] ?? dict["name"]) as? String }
            return nil
        }
    }
}

public enum CommunityTagger {
    /// Turns reader tags into suggestions. Genres, moods and tags only count when they are in the
    /// app's vocabulary, so a stray reader tag can't clutter the library; content warnings are kept as given.
    public static func suggestions(from book: HardcoverBook, vocabulary: TagVocabulary = .standard) -> [TagSuggestion] {
        var found: [TagSuggestion] = []
        func add(_ raw: String, _ facet: Facet?, _ confidence: Double, custom: Bool = false) {
            let tag = custom ? vocabulary.normalizeOrCustom(raw, preferring: facet) : vocabulary.normalize(raw, preferring: facet)
            guard let tag else { return }
            found.append(TagSuggestion(
                tag: tag, confidence: confidence,
                reason: "Readers on Hardcover tagged this “\(raw.lowercased())”", sources: [.community]
            ))
        }
        for raw in book.moods { add(raw, .mood, 0.7) }
        for raw in book.genres { add(raw, .genre, 0.65) }
        for raw in book.tags { add(raw, nil, 0.6) }
        for raw in book.contentWarnings { add(raw, .contentWarning, 0.7, custom: true) }
        return found
    }
}
