import Foundation

public enum ReadingStatus: String, Codable, CaseIterable, Sendable, Identifiable {
    case wantToRead
    case reading
    case read
    case didNotFinish

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .wantToRead: return "Want to read"
        case .reading: return "Reading"
        case .read: return "Read"
        case .didNotFinish: return "Did not finish"
        }
    }

    public var shortName: String {
        switch self {
        case .wantToRead: return "Want"
        case .reading: return "Reading"
        case .read: return "Read"
        case .didNotFinish: return "DNF"
        }
    }
}

public struct ImportedBook: Sendable, Equatable {
    public var title: String
    public var authors: [String]
    public var isbn: String?
    public var rating: Double?
    public var status: ReadingStatus
    public var dateAdded: Date?
    public var dateFinished: Date?
    public var pageCount: Int?
    public var year: Int?
    public var tags: [TagRef]
    public var review: String?

    public init(
        title: String, authors: [String], isbn: String? = nil, rating: Double? = nil,
        status: ReadingStatus, dateAdded: Date? = nil, dateFinished: Date? = nil,
        pageCount: Int? = nil, year: Int? = nil, tags: [TagRef] = [], review: String? = nil
    ) {
        self.title = title
        self.authors = authors
        self.isbn = isbn
        self.rating = rating
        self.status = status
        self.dateAdded = dateAdded
        self.dateFinished = dateFinished
        self.pageCount = pageCount
        self.year = year
        self.tags = tags
        self.review = review
    }
}

public enum ImportSource: String, Sendable {
    case storyGraph = "StoryGraph"
    case goodreads = "Goodreads"
}

public struct ImportResult: Sendable {
    public let source: ImportSource
    public let books: [ImportedBook]
    public let skippedRows: Int
}

public enum ImportError: Error, Equatable, LocalizedError {
    case empty
    case unrecognizedFormat

    public var errorDescription: String? {
        switch self {
        case .empty: return "The file has no books in it."
        case .unrecognizedFormat: return "This doesn't look like a StoryGraph or Goodreads export."
        }
    }
}

/// Reads library exports from StoryGraph and Goodreads.
public enum LibraryImporter {
    public static func importCSV(_ text: String, vocabulary: TagVocabulary = .standard) throws -> ImportResult {
        let rows = CSV.parse(text)
        guard let header = rows.first, rows.count > 1 else { throw ImportError.empty }
        let columns = Columns(header)
        let body = Array(rows.dropFirst())

        if columns.has("Read Status") || columns.has("Moods") || columns.has("ISBN/UID") {
            return convert(body, source: .storyGraph) { storyGraphBook($0, columns, vocabulary) }
        }
        if columns.has("Exclusive Shelf") || columns.has("My Rating") {
            return convert(body, source: .goodreads) { goodreadsBook($0, columns, vocabulary) }
        }
        throw ImportError.unrecognizedFormat
    }

    private static func convert(_ rows: [[String]], source: ImportSource, _ make: ([String]) -> ImportedBook?) -> ImportResult {
        var books: [ImportedBook] = []
        var skipped = 0
        for row in rows {
            if let book = make(row) { books.append(book) } else { skipped += 1 }
        }
        return ImportResult(source: source, books: books, skippedRows: skipped)
    }

    // MARK: StoryGraph

    static func storyGraphBook(_ row: [String], _ c: Columns, _ vocabulary: TagVocabulary) -> ImportedBook? {
        guard let title = c.value(row, "Title") else { return nil }
        let authors = list(c.value(row, "Authors", "Author"), separators: ",")
        var tags: [TagRef] = []

        for mood in list(c.value(row, "Moods"), separators: ",") {
            if let tag = vocabulary.normalizeOrCustom(mood, preferring: .mood) { tags.append(tag) }
        }
        if let pace = c.value(row, "Pace"), let tag = vocabulary.normalize(pace, preferring: .pace) {
            tags.append(tag)
        }
        if let driven = c.value(row, "Character- or Plot-Driven?")?.lowercased() {
            if driven.hasPrefix("character") { tags.append(TagRef(.style, "Character-driven")) }
            if driven.hasPrefix("plot") { tags.append(TagRef(.style, "Plot-driven")) }
        }
        for warning in list(c.value(row, "Content Warnings"), separators: ";,") {
            let cleaned = warning.replacingOccurrences(
                of: #"^(Graphic|Moderate|Minor)\s*:\s*"#, with: "", options: [.regularExpression, .caseInsensitive]
            )
            if let tag = vocabulary.normalizeOrCustom(cleaned, preferring: .contentWarning) { tags.append(tag) }
        }
        for raw in list(c.value(row, "Tags"), separators: ",") {
            if let tag = vocabulary.normalizeOrCustom(raw) { tags.append(tag) }
        }
        if let format = c.value(row, "Format")?.lowercased(), format.contains("audio") {
            tags.append(TagRef(.form, "Audiobook"))
        }

        let status: ReadingStatus
        switch c.value(row, "Read Status")?.lowercased() ?? "" {
        case "read": status = .read
        case "currently-reading", "currently reading", "paused": status = .reading
        case "did-not-finish", "did not finish", "dnf": status = .didNotFinish
        default: status = .wantToRead
        }

        return ImportedBook(
            title: title,
            authors: authors,
            isbn: cleanISBN(c.value(row, "ISBN/UID", "ISBN")),
            rating: c.value(row, "Star Rating").flatMap { Double($0) }.flatMap { $0 > 0 ? $0 : nil },
            status: status,
            dateAdded: DateParser.parse(c.value(row, "Date Added")),
            dateFinished: DateParser.parse(c.value(row, "Last Date Read")),
            pageCount: nil,
            year: nil,
            tags: unique(tags),
            review: c.value(row, "Review")
        )
    }

    // MARK: Goodreads

    static let goodreadsShelves: Set<String> = ["read", "to-read", "currently-reading", "did-not-finish", "dnf"]

    static func goodreadsBook(_ row: [String], _ c: Columns, _ vocabulary: TagVocabulary) -> ImportedBook? {
        guard let title = c.value(row, "Title") else { return nil }
        var authors = list(c.value(row, "Author"), separators: ";")
        authors += list(c.value(row, "Additional Authors"), separators: ",")

        let shelf = c.value(row, "Exclusive Shelf")?.lowercased() ?? ""
        let status: ReadingStatus
        switch shelf {
        case "read": status = .read
        case "currently-reading": status = .reading
        case "did-not-finish", "dnf", "abandoned": status = .didNotFinish
        default: status = .wantToRead
        }

        var tags: [TagRef] = []
        for shelfName in list(c.value(row, "Bookshelves"), separators: ",") {
            guard !goodreadsShelves.contains(shelfName.lowercased()) else { continue }
            let spaced = shelfName.replacingOccurrences(of: "-", with: " ")
            if let tag = vocabulary.normalizeOrCustom(spaced) { tags.append(tag) }
        }

        let year = c.value(row, "Original Publication Year").flatMap { Int($0) }
            ?? c.value(row, "Year Published").flatMap { Int($0) }

        return ImportedBook(
            title: title,
            authors: authors,
            isbn: cleanISBN(c.value(row, "ISBN13")) ?? cleanISBN(c.value(row, "ISBN")),
            rating: c.value(row, "My Rating").flatMap { Double($0) }.flatMap { $0 > 0 ? $0 : nil },
            status: status,
            dateAdded: DateParser.parse(c.value(row, "Date Added")),
            dateFinished: DateParser.parse(c.value(row, "Date Read")),
            pageCount: c.value(row, "Number of Pages").flatMap { Int($0) },
            year: year,
            tags: unique(tags),
            review: c.value(row, "My Review")
        )
    }

    // MARK: Helpers

    static func list(_ value: String?, separators: String) -> [String] {
        guard let value else { return [] }
        let set = CharacterSet(charactersIn: separators)
        return value.components(separatedBy: set)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    static func cleanISBN(_ value: String?) -> String? {
        guard let value else { return nil }
        let cleaned = value.uppercased().filter { $0.isNumber || $0 == "X" }
        return cleaned.count == 10 || cleaned.count == 13 ? cleaned : nil
    }

    static func unique(_ tags: [TagRef]) -> [TagRef] {
        var seen = Set<TagRef>()
        return tags.filter { seen.insert($0).inserted }
    }
}

/// Looks up columns by name, ignoring case and punctuation.
struct Columns {
    private let map: [String: Int]

    init(_ header: [String]) {
        var map: [String: Int] = [:]
        for (i, name) in header.enumerated() {
            let key = TagVocabulary.fold(name)
            if map[key] == nil { map[key] = i }
        }
        self.map = map
    }

    func has(_ name: String) -> Bool {
        map[TagVocabulary.fold(name)] != nil
    }

    /// The first non-empty value among the named columns.
    func value(_ row: [String], _ names: String...) -> String? {
        for name in names {
            guard let i = map[TagVocabulary.fold(name)], i < row.count else { continue }
            let value = row[i].trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty { return value }
        }
        return nil
    }
}

enum DateParser {
    static func parse(_ value: String?) -> Date? {
        guard let value, !value.isEmpty else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        for format in ["yyyy/MM/dd", "yyyy-MM-dd", "MM/dd/yyyy", "yyyy/MM/dd HH:mm:ss"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: value) { return date }
        }
        return nil
    }
}
