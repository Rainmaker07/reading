import Foundation

/// A book in an Open Library search result.
public struct OpenLibraryDoc: Decodable, Sendable, Identifiable, Hashable {
    public let key: String
    public let title: String
    public let authorName: [String]?
    public let firstPublishYear: Int?
    public let numberOfPagesMedian: Int?
    public let coverI: Int?
    public let subject: [String]?

    enum CodingKeys: String, CodingKey {
        case key
        case title
        case authorName = "author_name"
        case firstPublishYear = "first_publish_year"
        case numberOfPagesMedian = "number_of_pages_median"
        case coverI = "cover_i"
        case subject
    }

    public init(
        key: String, title: String, authorName: [String]? = nil, firstPublishYear: Int? = nil,
        numberOfPagesMedian: Int? = nil, coverI: Int? = nil, subject: [String]? = nil
    ) {
        self.key = key
        self.title = title
        self.authorName = authorName
        self.firstPublishYear = firstPublishYear
        self.numberOfPagesMedian = numberOfPagesMedian
        self.coverI = coverI
        self.subject = subject
    }

    public var id: String { key }

    public var coverURL: URL? {
        guard let coverI else { return nil }
        return URL(string: "https://covers.openlibrary.org/b/id/\(coverI)-M.jpg")
    }

    /// Vocabulary tags found among the book's Open Library subjects, offered as suggestions.
    public func suggestedTags(vocabulary: TagVocabulary = .standard, limit: Int = 8) -> [TagRef] {
        var seen = Set<TagRef>()
        var tags: [TagRef] = []
        for subject in subject ?? [] {
            guard let tag = vocabulary.normalize(subject), seen.insert(tag).inserted else { continue }
            tags.append(tag)
            if tags.count == limit { break }
        }
        return tags
    }
}

public struct OpenLibrarySearchResponse: Decodable, Sendable {
    public let numFound: Int?
    public let docs: [OpenLibraryDoc]
}

/// Builds Open Library search URLs.
public enum OpenLibrary {
    static let fields = "key,title,author_name,first_publish_year,number_of_pages_median,cover_i,subject"

    public static func searchURL(query: String, limit: Int = 20) -> URL {
        url([URLQueryItem(name: "q", value: query)], limit: limit)
    }

    public static func searchURL(isbn: String) -> URL {
        url([URLQueryItem(name: "isbn", value: isbn)], limit: 5)
    }

    public static func searchURL(subjects: [String], limit: Int = 20) -> URL {
        let query = subjects.map { "subject:\"\($0.lowercased())\"" }.joined(separator: " ")
        return url([URLQueryItem(name: "q", value: query)], limit: limit)
    }

    private static func url(_ items: [URLQueryItem], limit: Int) -> URL {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "openlibrary.org"
        components.path = "/search.json"
        components.queryItems = items + [
            URLQueryItem(name: "fields", value: fields),
            URLQueryItem(name: "limit", value: String(limit))
        ]
        return components.url!
    }
}
