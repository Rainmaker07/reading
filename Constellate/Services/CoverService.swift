import Foundation
import UIKit
import SwiftData
import ConstellateCore

/// Finds the best cover for a book by trying several free sources in turn:
/// Google Books, then Open Library at full size, then Apple's ebook artwork.
/// The first one that really returns a picture wins, and the choice is remembered on the book.
@MainActor
enum CoverService {
    private static let session: URLSession = {
        let config = URLConfiguration.make()
        return URLSession(configuration: config)
    }()

    /// Looks up covers for every book that has not been checked yet, one after another.
    static func resolveMissing(in books: [Book], context: ModelContext) async {
        guard !TagSuggestionService.isOffline else { return }
        for book in books where !book.coverChecked && book.customCoverData == nil {
            await resolve(book)
            try? context.save()
        }
    }

    /// Shrinks a picked photo to a cover-sized JPEG so the library stays light.
    static func prepareCustomCover(_ data: Data, maxHeight: CGFloat = 900) -> Data? {
        guard let image = UIImage(data: data), image.size.height > 0 else { return nil }
        let scale = min(1, maxHeight / image.size.height)
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let resized = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return resized.jpegData(compressionQuality: 0.85)
    }

    static func resolve(_ book: Book) async {
        let author = book.authors.first
        var candidates: [() async -> URL?] = []

        candidates.append {
            guard let url = CoverSources.googleBooksURL(isbn: book.isbn, title: book.title, author: author),
                  let data = await fetch(url) else { return nil }
            return CoverSources.parseGoogleBooks(data)
        }
        if let isbn = book.isbn, let url = CoverSources.openLibraryURL(isbn: isbn) {
            candidates.append { url }
        }
        if let existing = book.coverURLString, existing.contains("openlibrary.org") {
            let large = existing
                .replacingOccurrences(of: "-M.jpg", with: "-L.jpg")
                .replacingOccurrences(of: "-S.jpg", with: "-L.jpg")
            let withFlag = large.contains("?") ? large : large + "?default=false"
            if let url = URL(string: withFlag) { candidates.append { url } }
        }
        candidates.append {
            guard let url = CoverSources.iTunesURL(title: book.title, author: author),
                  let data = await fetch(url) else { return nil }
            return CoverSources.parseITunes(data, title: book.title)
        }

        for candidate in candidates {
            guard let url = await candidate(), await isPicture(url) else { continue }
            book.coverURLString = url.absoluteString
            break
        }
        // Even when nothing better turns up, do not ask again every launch.
        book.coverChecked = true
    }

    private static func fetch(_ url: URL) async -> Data? {
        guard let (data, response) = try? await session.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return data
    }

    /// A real cover, not a missing-image placeholder: an image response with a sensible size.
    /// Fetching it also warms the cache, so the library shows it straight away.
    private static func isPicture(_ url: URL) async -> Bool {
        guard let (data, response) = try? await session.data(from: url),
              let http = response as? HTTPURLResponse, http.statusCode == 200,
              (http.value(forHTTPHeaderField: "Content-Type") ?? "").hasPrefix("image"),
              data.count > 4_000 else { return false }
        return true
    }
}

private enum URLConfiguration {
    static func make() -> URLSessionConfiguration {
        let config = URLSessionConfiguration.default
        config.httpAdditionalHeaders = ["User-Agent": "Constellate/1.0 (personal book tracker)"]
        config.timeoutIntervalForRequest = 15
        config.urlCache = URLCache.shared
        config.requestCachePolicy = .returnCacheDataElseLoad
        return config
    }
}
