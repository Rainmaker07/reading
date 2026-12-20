import Foundation
import SwiftData
import ConstellateCore

@Model
final class Book {
    var uuid: UUID = UUID()
    var title: String = ""
    var authors: [String] = []
    var year: Int?
    var pageCount: Int?
    var isbn: String?
    var openLibraryKey: String?
    var coverURLString: String?
    var statusRaw: String = ReadingStatus.wantToRead.rawValue
    var rating: Double?
    var currentPage: Int?
    var dateAdded: Date = Date()
    var dateFinished: Date?
    var review: String?
    var coverHue: Double = 0.06
    var suggestedTagKeys: [String] = []
    /// One line per suggestion, "tag key", a tab, then why it was suggested.
    var suggestionReasonLines: [String] = []
    var dismissedTagKeys: [String] = []
    /// The description, fetched once from Open Library and kept for tag suggestions.
    var summary: String?
    /// True once the app has looked for a better cover, so it only does so once.
    var coverChecked: Bool = false
    /// True once "Suggest for all" has looked at this book, so a second pass skips it.
    var suggestionsChecked: Bool = false
    /// A cover the user picked themselves. It always wins over a downloaded one.
    @Attribute(.externalStorage) var customCoverData: Data?
    @Relationship(deleteRule: .nullify, inverse: \BookTag.books)
    var tags: [BookTag] = []

    init(
        title: String,
        authors: [String],
        status: ReadingStatus = .wantToRead,
        year: Int? = nil,
        pageCount: Int? = nil,
        isbn: String? = nil,
        rating: Double? = nil,
        dateAdded: Date = Date(),
        dateFinished: Date? = nil
    ) {
        self.uuid = UUID()
        self.title = title
        self.authors = authors
        self.statusRaw = status.rawValue
        self.year = year
        self.pageCount = pageCount
        self.isbn = isbn
        self.rating = rating
        self.dateAdded = dateAdded
        self.dateFinished = dateFinished
        self.coverHue = Book.hue(for: title)
    }

    var status: ReadingStatus {
        get { ReadingStatus(rawValue: statusRaw) ?? .wantToRead }
        set {
            statusRaw = newValue.rawValue
            if newValue == .read && dateFinished == nil { dateFinished = Date() }
        }
    }

    var authorLine: String {
        authors.isEmpty ? "Unknown author" : authors.joined(separator: ", ")
    }

    var coverURL: URL? {
        coverURLString.flatMap { URL(string: $0) }
    }

    var fingerprintID: String { uuid.uuidString }

    var tagRefs: Set<TagRef> { Set(tags.map(\.ref)) }

    var fingerprint: BookFingerprint {
        BookFingerprint(id: fingerprintID, tags: tagRefs)
    }

    var suggestedTags: [TagRef] {
        let existing = tagRefs
        return suggestedTagKeys.compactMap { TagRef(key: $0) }.filter { !existing.contains($0) }
    }

    func reason(for tag: TagRef) -> String? {
        let prefix = tag.key + "\t"
        return suggestionReasonLines.first { $0.hasPrefix(prefix) }.map { String($0.dropFirst(prefix.count)) }
    }

    func tags(in facet: Facet) -> [TagRef] {
        tagRefs.filter { $0.facet == facet }.sorted()
    }

    /// A warm cover colour picked from the title, so placeholder covers stay the same.
    static func hue(for title: String) -> Double {
        let warmHues: [Double] = [0.02, 0.05, 0.08, 0.11, 0.30, 0.55, 0.75, 0.93]
        let sum = title.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF }
        return warmHues[sum % warmHues.count]
    }
}

@Model
final class BookTag {
    var key: String = ""
    var name: String = ""
    var facetRaw: String = Facet.custom.rawValue
    var books: [Book] = []

    init(ref: TagRef) {
        self.key = ref.key
        self.name = ref.name
        self.facetRaw = ref.facet.rawValue
    }

    var ref: TagRef {
        TagRef(Facet(rawValue: facetRaw) ?? .custom, name)
    }
}
