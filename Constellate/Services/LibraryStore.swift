import Foundation
import SwiftData
import ConstellateCore

/// Everything that changes the library goes through here.
@MainActor
enum LibraryStore {
    static func tag(for ref: TagRef, in context: ModelContext) -> BookTag {
        let key = ref.key
        var descriptor = FetchDescriptor<BookTag>(predicate: #Predicate { $0.key == key })
        descriptor.fetchLimit = 1
        if let existing = try? context.fetch(descriptor).first {
            return existing
        }
        let tag = BookTag(ref: ref)
        context.insert(tag)
        return tag
    }

    static func add(_ ref: TagRef, to book: Book, in context: ModelContext) {
        book.suggestedTagKeys.removeAll { $0 == ref.key }
        book.suggestionReasonLines.removeAll { $0.hasPrefix(ref.key + "\t") }
        guard !book.tags.contains(where: { $0.key == ref.key }) else { return }
        book.tags.append(tag(for: ref, in: context))
    }

    static func remove(_ ref: TagRef, from book: Book) {
        book.tags.removeAll { $0.key == ref.key }
    }

    static func dismissSuggestion(_ ref: TagRef, for book: Book) {
        book.suggestedTagKeys.removeAll { $0 == ref.key }
        book.suggestionReasonLines.removeAll { $0.hasPrefix(ref.key + "\t") }
        if !book.dismissedTagKeys.contains(ref.key) {
            book.dismissedTagKeys.append(ref.key)
        }
    }

    /// Puts new suggestions first and keeps older ones that are still waiting for an answer.
    static func setSuggestions(_ suggestions: [TagSuggestion], for book: Book) {
        let newKeys = suggestions.map { $0.tag.key }
        let kept = book.suggestedTagKeys.filter { !newKeys.contains($0) }
        let keptLines = book.suggestionReasonLines.filter { line in kept.contains { line.hasPrefix($0 + "\t") } }
        book.suggestedTagKeys = newKeys + kept
        book.suggestionReasonLines = suggestions.map { "\($0.tag.key)\t\($0.reason)" } + keptLines
    }

    static func sameBook(_ book: Book, title: String, authors: [String]) -> Bool {
        book.title.lowercased() == title.lowercased()
            && (book.authors.first ?? "").lowercased() == (authors.first ?? "").lowercased()
    }

    @discardableResult
    static func addFromOpenLibrary(_ doc: OpenLibraryDoc, status: ReadingStatus, in context: ModelContext) -> Book {
        let book = Book(
            title: doc.title,
            authors: doc.authorName ?? [],
            status: status,
            year: doc.firstPublishYear,
            pageCount: doc.numberOfPagesMedian
        )
        book.openLibraryKey = doc.key
        book.coverURLString = doc.coverURL?.absoluteString
        book.suggestedTagKeys = doc.suggestedTags().map(\.key)
        context.insert(book)
        return book
    }

    struct ImportSummary {
        let source: ImportSource
        let added: Int
        let alreadyThere: Int
        let skipped: Int
    }

    static func importCSV(_ text: String, into context: ModelContext) throws -> ImportSummary {
        let result = try LibraryImporter.importCSV(text)
        var existing = (try? context.fetch(FetchDescriptor<Book>())) ?? []
        var added = 0
        var duplicates = 0

        for item in result.books {
            if existing.contains(where: { sameBook($0, title: item.title, authors: item.authors) }) {
                duplicates += 1
                continue
            }
            let book = Book(
                title: item.title,
                authors: item.authors,
                status: item.status,
                year: item.year,
                pageCount: item.pageCount,
                isbn: item.isbn,
                rating: item.rating,
                dateAdded: item.dateAdded ?? Date(),
                dateFinished: item.dateFinished
            )
            book.review = item.review
            context.insert(book)
            for ref in item.tags {
                add(ref, to: book, in: context)
            }
            existing.append(book)
            added += 1
        }
        try? context.save()
        return ImportSummary(source: result.source, added: added, alreadyThere: duplicates, skipped: result.skippedRows)
    }
}

enum LibraryIndex {
    static func engine(for books: [Book], facets: Set<Facet> = Set(Facet.allCases)) -> SimilarityEngine {
        SimilarityEngine(books: books.map(\.fingerprint), facets: facets)
    }
}
