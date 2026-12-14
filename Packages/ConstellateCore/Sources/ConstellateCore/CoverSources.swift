import Foundation

/// Where to look for a book's cover, in the order they tend to look best.
/// Pure URL building and parsing, so it can be tested without a network.
public enum CoverSources {
    // MARK: Google Books

    public static func googleBooksURL(isbn: String?, title: String, author: String?) -> URL? {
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
            URLQueryItem(name: "fields", value: "items(volumeInfo(imageLinks))")
        ]
        return parts?.url
    }

    /// The first usable cover in a Google Books response, upgraded to https and a bigger size.
    public static func parseGoogleBooks(_ data: Data) -> URL? {
        struct Response: Decodable {
            struct Item: Decodable {
                struct Info: Decodable {
                    struct Links: Decodable {
                        let thumbnail: String?
                        let smallThumbnail: String?
                    }
                    let imageLinks: Links?
                }
                let volumeInfo: Info?
            }
            let items: [Item]?
        }
        guard let response = try? JSONDecoder().decode(Response.self, from: data) else { return nil }
        for item in response.items ?? [] {
            guard let links = item.volumeInfo?.imageLinks,
                  let raw = links.thumbnail ?? links.smallThumbnail else { continue }
            return enlargeGoogle(raw)
        }
        return nil
    }

    static func enlargeGoogle(_ raw: String) -> URL? {
        var text = raw.replacingOccurrences(of: "http://", with: "https://")
        text = text.replacingOccurrences(of: "&edge=curl", with: "")
        if text.contains("zoom=") {
            text = text.replacingOccurrences(of: #"zoom=\d"#, with: "zoom=2", options: .regularExpression)
        } else {
            text += "&zoom=2"
        }
        return URL(string: text)
    }

    // MARK: Open Library

    /// Open Library's largest size. With `default=false` a missing cover is a 404 rather than a blank pixel.
    public static func openLibraryURL(coverID: Int) -> URL? {
        URL(string: "https://covers.openlibrary.org/b/id/\(coverID)-L.jpg?default=false")
    }

    public static func openLibraryURL(isbn: String) -> URL? {
        let digits = isbn.filter { $0.isNumber || $0 == "X" }
        guard digits.count >= 10 else { return nil }
        return URL(string: "https://covers.openlibrary.org/b/isbn/\(digits)-L.jpg?default=false")
    }

    // MARK: Apple (iTunes Search)

    public static func iTunesURL(title: String, author: String?) -> URL? {
        var parts = URLComponents(string: "https://itunes.apple.com/search")
        parts?.queryItems = [
            URLQueryItem(name: "term", value: [title, author].compactMap { $0 }.joined(separator: " ")),
            URLQueryItem(name: "entity", value: "ebook"),
            URLQueryItem(name: "limit", value: "3")
        ]
        return parts?.url
    }

    public static func parseITunes(_ data: Data, title: String) -> URL? {
        struct Response: Decodable {
            struct Result: Decodable {
                let trackName: String?
                let artworkUrl100: String?
            }
            let results: [Result]
        }
        guard let response = try? JSONDecoder().decode(Response.self, from: data) else { return nil }
        let wanted = normalized(title)
        for result in response.results {
            // Only take a result whose title matches, so a search never hands back the wrong book.
            guard let name = result.trackName, let art = result.artworkUrl100 else { continue }
            let found = normalized(name)
            guard found.contains(wanted) || wanted.contains(found) else { continue }
            let big = art.replacingOccurrences(of: #"\d+x\d+bb"#, with: "800x800bb", options: .regularExpression)
            return URL(string: big)
        }
        return nil
    }

    static func normalized(_ text: String) -> String {
        String(text.lowercased().filter { $0.isLetter || $0.isNumber })
    }
}
