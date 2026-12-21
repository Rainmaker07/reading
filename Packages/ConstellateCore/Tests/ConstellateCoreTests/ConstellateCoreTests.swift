import XCTest
@testable import ConstellateCore

final class TagVocabularyTests: XCTestCase {
    let vocabulary = TagVocabulary.standard

    func testAliasesAndSpellingsBecomeOneTag() {
        XCTAssertEqual(vocabulary.normalize("enemies-to-lovers"), TagRef(.trope, "Enemies to lovers"))
        XCTAssertEqual(vocabulary.normalize("Enemies To Lovers"), TagRef(.trope, "Enemies to lovers"))
        XCTAssertEqual(vocabulary.normalize("e2l"), TagRef(.trope, "Enemies to lovers"))
        XCTAssertEqual(vocabulary.normalize("Sci-Fi"), TagRef(.genre, "Science fiction"))
        XCTAssertEqual(vocabulary.normalize("fast-paced"), TagRef(.pace, "Fast"))
    }

    func testFacetHintPicksTheRightFacet() {
        XCTAssertEqual(vocabulary.normalize("small town")?.facet, .trope)
        XCTAssertEqual(vocabulary.normalize("small town", preferring: .setting), TagRef(.setting, "Small town"))
        XCTAssertEqual(vocabulary.normalize("fast", preferring: .pace), TagRef(.pace, "Fast"))
    }

    func testUnknownTagsBecomeCustomOnlyWhenAsked() {
        XCTAssertNil(vocabulary.normalize("Pirates"))
        XCTAssertEqual(vocabulary.normalizeOrCustom("pirates"), TagRef(.custom, "Pirates"))
        XCTAssertEqual(vocabulary.normalizeOrCustom("gloomy", preferring: .mood), TagRef(.mood, "Gloomy"))
        XCTAssertNil(vocabulary.normalizeOrCustom("   "))
    }

    func testKeysRoundTrip() {
        let tag = TagRef(.style, "Lyrical prose")
        XCTAssertEqual(TagRef(key: tag.key), tag)
        XCTAssertNil(TagRef(key: "nonsense"))
        XCTAssertNil(TagRef(key: "planet|Mars"))
    }
}

final class CSVTests: XCTestCase {
    func testQuotesCommasAndLineBreaks() {
        let text = "\u{FEFF}Title,Note\r\n\"Hello, world\",\"She said \"\"hi\"\"\"\r\n\"Two\nlines\",plain\n"
        let rows = CSV.parse(text)
        XCTAssertEqual(rows.count, 3)
        XCTAssertEqual(rows[0], ["Title", "Note"])
        XCTAssertEqual(rows[1], ["Hello, world", "She said \"hi\""])
        XCTAssertEqual(rows[2], ["Two\nlines", "plain"])
    }

    func testEmptyFieldsAreKept() {
        XCTAssertEqual(CSV.parse("a,,c\n"), [["a", "", "c"]])
    }
}

final class ImportTests: XCTestCase {
    func testStoryGraphExport() throws {
        let csv = #"""
        Title,Authors,Contributors,ISBN/UID,Format,Read Status,Date Added,Last Date Read,Dates Read,Read Count,Moods,Pace,Character- or Plot-Driven?,Strong Character Development?,Loveable Characters?,Diverse Characters?,Flawed Characters?,Star Rating,Review,Content Warnings,Content Warning Description,Tags,Owned?
        Piranesi,Susanna Clarke,,9781635575996,hardcover,read,2026/01/02,2026/01/20,,1,"mysterious, reflective, dreamy",slow,Character,Yes,Yes,No,Yes,4.5,Loved it,Graphic: Violence; Moderate: Death,,"found family, pirates",No
        The Hobbit,J.R.R. Tolkien,,9780547928227,audio,to-read,2026/02/01,,,0,,,,,,,,,,,,,No
        """#
        let result = try LibraryImporter.importCSV(csv)
        XCTAssertEqual(result.source, .storyGraph)
        XCTAssertEqual(result.books.count, 2)

        let piranesi = result.books[0]
        XCTAssertEqual(piranesi.title, "Piranesi")
        XCTAssertEqual(piranesi.authors, ["Susanna Clarke"])
        XCTAssertEqual(piranesi.isbn, "9781635575996")
        XCTAssertEqual(piranesi.rating, 4.5)
        XCTAssertEqual(piranesi.status, .read)
        XCTAssertNotNil(piranesi.dateFinished)
        XCTAssertTrue(piranesi.tags.contains(TagRef(.mood, "Mysterious")))
        XCTAssertTrue(piranesi.tags.contains(TagRef(.mood, "Dreamy")))
        XCTAssertTrue(piranesi.tags.contains(TagRef(.pace, "Slow")))
        XCTAssertTrue(piranesi.tags.contains(TagRef(.style, "Character-driven")))
        XCTAssertTrue(piranesi.tags.contains(TagRef(.contentWarning, "Violence")))
        XCTAssertTrue(piranesi.tags.contains(TagRef(.contentWarning, "Death")))
        XCTAssertTrue(piranesi.tags.contains(TagRef(.trope, "Found family")))
        XCTAssertTrue(piranesi.tags.contains(TagRef(.custom, "Pirates")))

        let hobbit = result.books[1]
        XCTAssertEqual(hobbit.status, .wantToRead)
        XCTAssertNil(hobbit.rating)
        XCTAssertTrue(hobbit.tags.contains(TagRef(.form, "Audiobook")))
    }

    func testGoodreadsExport() throws {
        let csv = #"""
        Book Id,Title,Author,Author l-f,Additional Authors,ISBN,ISBN13,My Rating,Average Rating,Publisher,Binding,Number of Pages,Year Published,Original Publication Year,Date Read,Date Added,Bookshelves,Bookshelves with positions,Exclusive Shelf,My Review,Spoiler,Private Notes,Read Count,Owned Copies
        1,Circe,Madeline Miller,"Miller, Madeline",,"=""0316556343""","=""9780316556347""",4,4.27,Little Brown,Hardcover,393,2018,2018,2025/11/03,2025/10/01,"retelling, sci-fi, read",,read,,,,1,0
        2,Dune,Frank Herbert,"Herbert, Frank",,,,0,4.27,Ace,Paperback,612,1990,1965,,2025/10/02,to-read,,to-read,,,,0,0
        """#
        let result = try LibraryImporter.importCSV(csv)
        XCTAssertEqual(result.source, .goodreads)
        XCTAssertEqual(result.books.count, 2)

        let circe = result.books[0]
        XCTAssertEqual(circe.isbn, "9780316556347")
        XCTAssertEqual(circe.rating, 4)
        XCTAssertEqual(circe.pageCount, 393)
        XCTAssertEqual(circe.year, 2018)
        XCTAssertEqual(circe.status, .read)
        XCTAssertEqual(Set(circe.tags), [TagRef(.trope, "Retelling"), TagRef(.genre, "Science fiction")])

        let dune = result.books[1]
        XCTAssertEqual(dune.status, .wantToRead)
        XCTAssertNil(dune.rating)
        XCTAssertEqual(dune.year, 1965)
    }

    func testUnknownFileIsRejected() {
        XCTAssertThrowsError(try LibraryImporter.importCSV("Name,Price\nTea,3\n")) { error in
            XCTAssertEqual(error as? ImportError, .unrecognizedFormat)
        }
        XCTAssertThrowsError(try LibraryImporter.importCSV("")) { error in
            XCTAssertEqual(error as? ImportError, .empty)
        }
    }
}

final class SimilarityTests: XCTestCase {
    let fantasy = TagRef(.genre, "Fantasy")
    let dreamy = TagRef(.mood, "Dreamy")
    let lyrical = TagRef(.style, "Lyrical prose")
    let circus = TagRef(.setting, "Circus")
    let heist = TagRef(.trope, "Heist")
    let fast = TagRef(.pace, "Fast")
    let space = TagRef(.setting, "Space")

    func makeEngine() -> SimilarityEngine {
        SimilarityEngine(books: [
            BookFingerprint(id: "seed", tags: [fantasy, dreamy, lyrical, circus]),
            BookFingerprint(id: "rare", tags: [fantasy, circus]),
            BookFingerprint(id: "common", tags: [fantasy, heist]),
            BookFingerprint(id: "style", tags: [space, dreamy, lyrical]),
            BookFingerprint(id: "other", tags: [fantasy, heist, fast]),
            BookFingerprint(id: "lonely", tags: [space, fast])
        ])
    }

    func testRareSharedTagsCountMore() {
        let connections = makeEngine().connections(for: "seed", limit: 10)
        let ids = connections.map(\.id)
        XCTAssertFalse(ids.contains("seed"))
        XCTAssertFalse(ids.contains("lonely"))
        guard let rare = ids.firstIndex(of: "rare"), let common = ids.firstIndex(of: "common") else {
            return XCTFail("Expected both books to connect")
        }
        XCTAssertLessThan(rare, common)
        XCTAssertEqual(connections.first(where: { $0.id == "rare" })?.shared.first, circus)
    }

    func testStyleBiasChangesTheOrder() {
        let engine = makeEngine()
        let contentFirst = engine.connections(for: "seed", limit: 10, styleBias: 0).map(\.id)
        let styleFirst = engine.connections(for: "seed", limit: 10, styleBias: 1).map(\.id)
        XCTAssertEqual(contentFirst.first, "rare")
        XCTAssertEqual(styleFirst.first, "style")
    }

    func testRankHonoursIncludeExcludeAndSeed() {
        let engine = makeEngine()
        let ranked = engine.rank(include: [fantasy], exclude: [heist], seedID: "seed")
        let ids = ranked.map(\.id)
        XCTAssertFalse(ids.contains("common"))
        XCTAssertFalse(ids.contains("other"))
        XCTAssertFalse(ids.contains("seed"))
        XCTAssertEqual(ids.first, "rare")

        let limited = engine.rank(include: [fantasy], exclude: [], seedID: nil, candidates: ["common"])
        XCTAssertEqual(limited.map(\.id), ["common"])
        XCTAssertTrue(engine.rank(include: [], exclude: [], seedID: nil).isEmpty)
    }

    func testFacetFilterAndMatchPercent() {
        let moodOnly = SimilarityEngine(books: makeEngine().books, facets: [.mood])
        XCTAssertEqual(moodOnly.fingerprint(for: "seed")?.tags, [dreamy])
        XCTAssertEqual(Connection(id: "x", score: 0.25, shared: []).matchPercent, 50)
        XCTAssertEqual(Connection(id: "x", score: 1, shared: []).matchPercent, 100)
    }
}

final class TasteMapTests: XCTestCase {
    func testLayoutStaysInsideAndIsStable() {
        let edges = [GraphEdge(a: 0, b: 1, weight: 0.8), GraphEdge(a: 2, b: 3, weight: 0.8)]
        let first = ForceLayout.layout(nodeCount: 4, edges: edges)
        let second = ForceLayout.layout(nodeCount: 4, edges: edges)
        XCTAssertEqual(first, second)
        XCTAssertEqual(first.count, 4)
        for point in first {
            XCTAssertTrue((0...1).contains(point.x))
            XCTAssertTrue((0...1).contains(point.y))
        }
        func distance(_ a: LayoutPoint, _ b: LayoutPoint) -> Double {
            ((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y)).squareRoot()
        }
        XCTAssertLessThan(distance(first[0], first[1]), distance(first[0], first[2]))
    }

    func testClusterSpreadsInBothDirections() {
        // A ring of four books must form a shape, not a line along a wall.
        let ring = [
            GraphEdge(a: 0, b: 1, weight: 0.7), GraphEdge(a: 1, b: 2, weight: 0.7),
            GraphEdge(a: 2, b: 3, weight: 0.7), GraphEdge(a: 3, b: 0, weight: 0.7)
        ]
        let points = ForceLayout.layout(nodeCount: 4, edges: ring)
        let xs = points.map(\.x)
        let ys = points.map(\.y)
        XCTAssertGreaterThan((xs.max() ?? 0) - (xs.min() ?? 0), 0.3)
        XCTAssertGreaterThan((ys.max() ?? 0) - (ys.min() ?? 0), 0.3)
        let sameColumn = Set(xs.map { ($0 * 100).rounded() }).count == 1
        XCTAssertFalse(sameColumn)
    }

    func testDeclutterSeparatesStackedBooks() {
        let stacked = [LayoutPoint(x: 100, y: 100), LayoutPoint(x: 100, y: 100), LayoutPoint(x: 110, y: 105)]
        let spread = ForceLayout.declutter(stacked, minDX: 80, minDY: 40, minX: 0, maxX: 300, minY: 0, maxY: 300)
        XCTAssertEqual(spread.count, 3)
        for i in 0..<3 {
            for j in (i + 1)..<3 {
                let farAcross = abs(spread[i].x - spread[j].x) >= 79
                let farDown = abs(spread[i].y - spread[j].y) >= 39
                XCTAssertTrue(farAcross || farDown, "Books \(i) and \(j) still overlap")
            }
        }
        for point in spread {
            XCTAssertTrue((0...300).contains(point.x))
            XCTAssertTrue((0...300).contains(point.y))
        }
        XCTAssertEqual(spread, ForceLayout.declutter(stacked, minDX: 80, minDY: 40, minX: 0, maxX: 300, minY: 0, maxY: 300))
    }

    func testClustersGetLabels() {
        let dreamy = TagRef(.mood, "Dreamy")
        let lyrical = TagRef(.style, "Lyrical prose")
        let space = TagRef(.setting, "Space")
        let found = TagRef(.trope, "Found family")
        let engine = SimilarityEngine(books: [
            BookFingerprint(id: "a", tags: [dreamy, lyrical]),
            BookFingerprint(id: "b", tags: [dreamy, lyrical]),
            BookFingerprint(id: "c", tags: [space, found]),
            BookFingerprint(id: "d", tags: [space, found])
        ])
        let map = TasteMap(engine: engine)
        XCTAssertEqual(map.nodes.count, 4)
        XCTAssertEqual(map.edges.count, 2)
        XCTAssertEqual(Set(map.labels.map(\.title)), ["Found family", "Dreamy"])
        XCTAssertTrue(map.labels.allSatisfy { $0.members.count == 2 })
        XCTAssertEqual(TasteMap.components(nodeCount: 3, edges: [GraphEdge(a: 0, b: 2, weight: 1)]), [[0, 2], [1]])
    }

    func testEmptyAndSingleBookMaps() {
        XCTAssertTrue(ForceLayout.layout(nodeCount: 0, edges: []).isEmpty)
        XCTAssertEqual(ForceLayout.layout(nodeCount: 1, edges: []), [LayoutPoint(x: 0.5, y: 0.5)])
        XCTAssertTrue(TasteMap(engine: SimilarityEngine(books: [])).nodes.isEmpty)
    }
}

final class OpenLibraryTests: XCTestCase {
    func testDecodesSearchResults() throws {
        let json = """
        {"numFound": 1, "docs": [{"key": "/works/OL1W", "title": "The Night Circus",
          "author_name": ["Erin Morgenstern"], "first_publish_year": 2011, "number_of_pages_median": 512,
          "cover_i": 123, "subject": ["Fiction, fantasy, general", "Circus", "Magic", "Love stories", "Nonsense"]}]}
        """
        let response = try JSONDecoder().decode(OpenLibrarySearchResponse.self, from: Data(json.utf8))
        let doc = try XCTUnwrap(response.docs.first)
        XCTAssertEqual(doc.title, "The Night Circus")
        XCTAssertEqual(doc.coverURL?.absoluteString, "https://covers.openlibrary.org/b/id/123-M.jpg")
        XCTAssertEqual(doc.suggestedTags(), [TagRef(.genre, "Fantasy"), TagRef(.setting, "Circus"), TagRef(.genre, "Romance")])
    }

    func testSearchURLs() {
        let query = OpenLibrary.searchURL(query: "night circus").absoluteString
        XCTAssertTrue(query.hasPrefix("https://openlibrary.org/search.json?q=night%20circus"))
        XCTAssertTrue(query.contains("limit=20"))
        XCTAssertTrue(OpenLibrary.searchURL(isbn: "9780385534635").absoluteString.contains("isbn=9780385534635"))
        let subjects = OpenLibrary.searchURL(subjects: ["Found family"]).absoluteString
        XCTAssertTrue(subjects.contains("subject:%22found%20family%22"))
    }
}

final class TagSuggestionTests: XCTestCase {
    func testEveryCuePointsAtARealVocabularyTag() {
        for cue in KeywordTagger.cues {
            XCTAssertEqual(
                TagVocabulary.standard.normalize(cue.tag.name, preferring: cue.tag.facet), cue.tag,
                "\(cue.tag.key) is not in the vocabulary"
            )
            XCTAssertFalse(cue.phrases.isEmpty)
            XCTAssertTrue((0...1).contains(cue.weight))
        }
    }

    func testKeywordTaggerFindsTagsAndExplainsWhy() {
        let text = "A quiet, dreamlike story about a found family of misfits who plan a heist in a Victorian circus."
        let found = KeywordTagger.suggestions(in: text)
        let tags = Set(found.map(\.tag))
        XCTAssertTrue(tags.contains(TagRef(.trope, "Found family")))
        XCTAssertTrue(tags.contains(TagRef(.trope, "Heist")))
        XCTAssertTrue(tags.contains(TagRef(.mood, "Dreamy")))
        XCTAssertTrue(tags.contains(TagRef(.setting, "Victorian era")))
        XCTAssertTrue(tags.contains(TagRef(.setting, "Circus")))
        let family = found.first { $0.tag == TagRef(.trope, "Found family") }
        XCTAssertEqual(family?.reason, "Mentions “found family”")
        XCTAssertEqual(family?.sources, [.description])
    }

    func testOnlyWholeWordsMatch() {
        XCTAssertFalse(KeywordTagger.suggestions(in: "An oceanic theory of ambient music").contains { $0.tag == TagRef(.setting, "Sea") })
        XCTAssertTrue(KeywordTagger.suggestions(in: "She sails across the ocean.").contains { $0.tag == TagRef(.setting, "Sea") })
        XCTAssertTrue(KeywordTagger.suggestions(in: "").isEmpty)
    }

    func testSeveralMatchesRaiseConfidence() {
        let one = KeywordTagger.suggestions(in: "Told in letters.").first { $0.tag == TagRef(.style, "Epistolary") }
        let two = KeywordTagger.suggestions(in: "An epistolary novel told in letters and diary entries and journals.")
            .first { $0.tag == TagRef(.style, "Epistolary") }
        XCTAssertNotNil(one)
        XCTAssertGreaterThan(two?.confidence ?? 0, one?.confidence ?? 1)
    }

    func testSubjectsBecomeTags() {
        let found = SubjectTagger.suggestions(from: ["Fiction, fantasy, general", "Circus", "Magic", "Nonsense"])
        XCTAssertEqual(found.map(\.tag), [TagRef(.genre, "Fantasy"), TagRef(.setting, "Circus")])
        XCTAssertEqual(found.first?.reason, "Listed under “Fiction, fantasy, general” on Open Library")
    }

    func testReplyParserAcceptsCommonShapes() {
        let reply = """
        mood: Dreamy, Mysterious
        - Found family (trope)
        2. "Slow"
        ["Heist", "Totally Made Up"]
        Style: lyrical prose
        """
        let tags = ModelReplyParser.parse(reply)
        XCTAssertEqual(
            tags,
            [
                TagRef(.mood, "Dreamy"), TagRef(.mood, "Mysterious"), TagRef(.trope, "Found family"),
                TagRef(.pace, "Slow"), TagRef(.trope, "Heist"), TagRef(.style, "Lyrical prose")
            ]
        )
        XCTAssertTrue(ModelReplyParser.parse("NONE").isEmpty)
        XCTAssertTrue(ModelReplyParser.parse("   ").isEmpty)
        XCTAssertEqual(ModelReplyParser.parse("mood: Fast"), [TagRef(.pace, "Fast")])
    }

    func testMergingCombinesDropsAndCaps() {
        let dreamy = TagRef(.mood, "Dreamy")
        let fromText = [
            TagSuggestion(tag: dreamy, confidence: 0.5, reason: "Mentions “dreamlike”", sources: [.description]),
            TagSuggestion(tag: TagRef(.trope, "Heist"), confidence: 0.3, reason: "weak", sources: [.description]),
            TagSuggestion(tag: TagRef(.mood, "Cozy"), confidence: 0.6, reason: "", sources: [.description]),
            TagSuggestion(tag: TagRef(.mood, "Funny"), confidence: 0.6, reason: "", sources: [.description]),
            TagSuggestion(tag: TagRef(.mood, "Dark"), confidence: 0.6, reason: "", sources: [.description]),
            TagSuggestion(tag: TagRef(.setting, "Circus"), confidence: 0.9, reason: "", sources: [.description])
        ]
        let fromModel = [TagSuggestion(tag: dreamy, confidence: 0.6, reason: "Suggested by the on-device model", sources: [.model])]
        let merged = SuggestionMerger.merge([fromText, fromModel], excluding: [TagRef(.setting, "Circus")])

        let dreamySuggestion = merged.first { $0.tag == dreamy }
        XCTAssertEqual(dreamySuggestion?.confidence ?? 0, 0.8, accuracy: 0.0001)
        XCTAssertEqual(dreamySuggestion?.sources, [.description, .model])
        XCTAssertEqual(dreamySuggestion?.reason, "Mentions “dreamlike” · Suggested by the on-device model")
        XCTAssertEqual(merged.first?.tag, dreamy, "Agreement should rank first")
        XCTAssertFalse(merged.contains { $0.tag == TagRef(.trope, "Heist") }, "Below the minimum confidence")
        XCTAssertFalse(merged.contains { $0.tag == TagRef(.setting, "Circus") }, "Excluded")
        XCTAssertEqual(merged.filter { $0.tag.facet == .mood }.count, 3, "At most three moods")
    }

    func testPromptListsTheBookAndOnlyAllowedTags() {
        let prompt = SuggestionPrompt(
            title: "Piranesi", authors: ["Susanna Clarke"], year: 2020,
            summary: "A man lives in an endless house.", subjects: ["Fantasy"]
        )
        XCTAssertTrue(prompt.prompt.contains("Book: Piranesi"))
        XCTAssertTrue(prompt.prompt.contains("Author: Susanna Clarke"))
        XCTAssertTrue(prompt.prompt.contains("Description: A man lives in an endless house."))
        XCTAssertTrue(prompt.prompt.contains("trope: Found family"))
        XCTAssertTrue(prompt.prompt.contains("pace: Slow, Medium, Fast"))
        XCTAssertFalse(prompt.prompt.contains("contentWarning"))
        XCTAssertTrue(prompt.instructions.contains("NONE"))

        let blank = SuggestionPrompt(title: "Obscure", authors: [], year: nil, summary: nil, subjects: [])
        XCTAssertTrue(blank.prompt.contains("Description: none available."))
    }

    func testWorkDescriptionComesInTwoShapes() throws {
        let plain = try JSONDecoder().decode(OpenLibraryWork.self, from: Data(#"{"description": "A plain one.", "subjects": ["Magic"]}"#.utf8))
        XCTAssertEqual(plain.cleanSummary, "A plain one.")
        XCTAssertEqual(plain.subjects, ["Magic"])

        let object = #"{"description": {"type": "/type/text", "value": "See [the book](https://example.com) now.\r\n\r\n----------\r\nSource: somewhere"}}"#
        let wrapped = try JSONDecoder().decode(OpenLibraryWork.self, from: Data(object.utf8))
        XCTAssertEqual(wrapped.cleanSummary, "See the book now.")

        let none = try JSONDecoder().decode(OpenLibraryWork.self, from: Data("{}".utf8))
        XCTAssertNil(none.cleanSummary)
        XCTAssertEqual(OpenLibrary.workURL(key: "/works/OL1W")?.absoluteString, "https://openlibrary.org/works/OL1W.json")
        XCTAssertNil(OpenLibrary.workURL(key: "/authors/OL1A"))
    }
}

final class CoverSourcesTests: XCTestCase {
    func testGoogleQueryPrefersISBN() {
        let url = CoverSources.googleBooksURL(isbn: "978-0-7475-3269-9", title: "x", author: nil)
        XCTAssertTrue(url?.absoluteString.contains("isbn:9780747532699") == true)
        let byTitle = CoverSources.googleBooksURL(isbn: nil, title: "Piranesi", author: "Clarke")
        XCTAssertTrue(byTitle?.absoluteString.contains("intitle:Piranesi") == true)
    }

    func testGoogleParseUpgradesLink() {
        let json = #"{"items":[{"volumeInfo":{}},{"volumeInfo":{"imageLinks":{"thumbnail":"http://books.google.com/books/content?id=abc&printsec=frontcover&img=1&zoom=1&edge=curl"}}}]}"#
        let url = CoverSources.parseGoogleBooks(Data(json.utf8))
        XCTAssertEqual(url?.absoluteString, "https://books.google.com/books/content?id=abc&printsec=frontcover&img=1&zoom=2")
        XCTAssertNil(CoverSources.parseGoogleBooks(Data("{}".utf8)))
    }

    func testOpenLibraryURLs() {
        XCTAssertEqual(CoverSources.openLibraryURL(coverID: 7)?.absoluteString, "https://covers.openlibrary.org/b/id/7-L.jpg?default=false")
        XCTAssertNil(CoverSources.openLibraryURL(isbn: "12"))
        XCTAssertNotNil(CoverSources.openLibraryURL(isbn: "9780747532699"))
    }

    func testITunesNeedsMatchingTitle() {
        let json = #"{"results":[{"trackName":"Other Book","artworkUrl100":"https://a/100x100bb.jpg"},{"trackName":"Piranesi: A Novel","artworkUrl100":"https://a/img/100x100bb.jpg"}]}"#
        XCTAssertEqual(CoverSources.parseITunes(Data(json.utf8), title: "Piranesi")?.absoluteString, "https://a/img/800x800bb.jpg")
        XCTAssertNil(CoverSources.parseITunes(Data(json.utf8), title: "Dune"))
    }
}

final class OnlineTagTests: XCTestCase {
    func testGoogleInfoNeedsMatchingTitle() {
        let json = #"{"items":[{"volumeInfo":{"title":"Other","description":"No"}},{"volumeInfo":{"title":"Piranesi","description":"An endless house.","categories":["Fiction / Fantasy / Contemporary"]}}]}"#
        let info = GoogleBooksInfo.parse(Data(json.utf8), title: "Piranesi")
        XCTAssertEqual(info?.description, "An endless house.")
        XCTAssertEqual(info?.categories, ["Fiction", "Fantasy", "Contemporary"])
        XCTAssertNil(GoogleBooksInfo.parse(Data(json.utf8), title: "Dune"))
    }

    func testHardcoverParsesObjectOrStringResults() {
        let doc = #"{"hits":[{"document":{"id":"42","title":"Piranesi","moods":["Mysterious","Reflective"],"genres":["Fantasy"],"tags":["Unreliable narrator"],"content_warnings":["Confinement"]}}]}"#
        let wrapped: [String: Any] = ["data": ["search": ["results": doc]]]
        let asObject = String(data: try! JSONSerialization.data(withJSONObject: wrapped), encoding: .utf8)!
        let asRaw = #"{"data":{"search":{"results":"# + doc + #"}}}"#
        for body in [asObject, asRaw] {
            let book = HardcoverBook.parseSearch(Data(body.utf8), title: "Piranesi")
            XCTAssertEqual(book?.id, 42)
            XCTAssertEqual(book?.moods, ["Mysterious", "Reflective"])
            XCTAssertEqual(book?.contentWarnings, ["Confinement"])
        }
        XCTAssertNil(HardcoverBook.parseSearch(Data(asRaw.utf8), title: "Dune"))
        XCTAssertNil(HardcoverBook.parseSearch(Data("{}".utf8), title: "Piranesi"))
    }

    func testCommunityTaggerKeepsOnlyKnownTagsExceptWarnings() {
        let book = HardcoverBook(id: 1, genres: ["Fantasy"], moods: ["Mysterious", "zzzz nonsense"], tags: [], contentWarnings: ["Confinement"])
        let out = CommunityTagger.suggestions(from: book)
        XCTAssertTrue(out.contains { $0.tag.name == "Mysterious" })
        XCTAssertFalse(out.contains { $0.tag.name.lowercased().contains("zzzz") })
        XCTAssertTrue(out.contains { $0.tag.facet == .contentWarning && $0.tag.name == "Confinement" })
        XCTAssertTrue(out.allSatisfy { $0.sources == [.community] })
    }

    func testSearchBodyIsJSON() {
        let body = HardcoverBook.searchBody(title: "Piranesi", author: "Clarke")
        let object = body.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        XCTAssertNotNil(object?["query"])
    }
}

final class RegionTests: XCTestCase {
    func testTwoSeparatedGroupsGetTheirOwnNames() {
        var positions: [LayoutPoint] = []
        var tags: [Set<TagRef>] = []
        for i in 0..<5 {
            positions.append(LayoutPoint(x: 0.2 + Double(i) * 0.01, y: 0.2))
            tags.append([TagRef(.mood, "Dreamy")])
        }
        for i in 0..<5 {
            positions.append(LayoutPoint(x: 0.8 + Double(i) * 0.01, y: 0.8))
            tags.append([TagRef(.mood, "Tense")])
        }
        let labels = Regions.labels(positions: positions, tags: tags, weight: { _ in 1 })
        XCTAssertEqual(Set(labels.map(\.title)), ["Dreamy", "Tense"])
        XCTAssertTrue(labels.allSatisfy { $0.count == 5 })
    }

    func testTooFewBooksGiveNoRegions() {
        let few = (0..<4).map { LayoutPoint(x: Double($0) / 4, y: 0.5) }
        XCTAssertTrue(Regions.labels(positions: few, tags: few.map { _ in [TagRef(.mood, "Dreamy")] }, weight: { _ in 1 }).isEmpty)
    }

    func testRegionNamesAreNotReused() {
        let positions = (0..<12).map { LayoutPoint(x: $0 < 6 ? 0.2 : 0.8, y: 0.5 + Double($0 % 6) * 0.01) }
        let tags = positions.map { _ in Set([TagRef(.mood, "Dreamy")]) }
        let labels = Regions.labels(positions: positions, tags: tags, weight: { _ in 1 })
        XCTAssertEqual(labels.count, 1)
    }
}

final class ClaudeTaggingTests: XCTestCase {
    private func response(_ tags: [[String: String]], stop: String = "end_turn") -> Data {
        let inner = try! JSONSerialization.data(withJSONObject: ["tags": tags])
        let root: [String: Any] = [
            "stop_reason": stop,
            "content": [["type": "thinking", "thinking": ""], ["type": "text", "text": String(data: inner, encoding: .utf8)!]]
        ]
        return try! JSONSerialization.data(withJSONObject: root)
    }

    func testRequestBodyCarriesModelSchemaAndVocabulary() throws {
        let prompt = ClaudeTagging.userPrompt(
            title: "Piranesi", authors: ["Susanna Clarke"], year: 2020, summary: "An endless house.",
            subjects: ["Fantasy"], readerTags: ["dreamy"]
        )
        XCTAssertTrue(prompt.contains("Piranesi"))
        XCTAssertTrue(prompt.contains("mood:"))
        XCTAssertTrue(prompt.contains("dreamy"))
        let body = try XCTUnwrap(ClaudeTagging.requestBody(model: "claude-opus-5-5", prompt: prompt, withFallbacks: true))
        let json = try XCTUnwrap(try JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(json["model"] as? String, "claude-opus-5-5")
        XCTAssertEqual(json["fallbacks"] as? String, "default")
        let format = ((json["output_config"] as? [String: Any])?["format"] as? [String: Any])
        XCTAssertEqual(format?["type"] as? String, "json_schema")
        let plain = try XCTUnwrap(ClaudeTagging.requestBody(model: "claude-haiku-5-5", prompt: prompt, withFallbacks: false))
        XCTAssertNil((try JSONSerialization.jsonObject(with: plain) as? [String: Any])?["fallbacks"])
    }

    func testKnownAndCustomTagsAreSplitByConfidence() throws {
        let data = response([
            ["facet": "mood", "name": "Mysterious", "why": "A house full of secrets"],
            ["facet": "trope", "name": "Locked-room puzzle", "why": "One house, one mystery"],
            ["facet": "nonsense", "name": "Zzz", "why": "x"]
        ])
        let result = try XCTUnwrap(ClaudeTagging.parse(data))
        XCTAssertFalse(result.refused)
        XCTAssertEqual(result.suggestions.count, 2)
        let known = try XCTUnwrap(result.suggestions.first { $0.tag.name == "Mysterious" })
        XCTAssertEqual(known.reason, "A house full of secrets")
        XCTAssertEqual(known.sources, [.claude])
        let custom = try XCTUnwrap(result.suggestions.first { $0.tag.facet == .trope })
        XCTAssertLessThan(custom.confidence, known.confidence)
    }

    func testCapsAndDuplicates() throws {
        let data = response([
            ["facet": "genre", "name": "Fantasy", "why": "a"], ["facet": "genre", "name": "Mystery", "why": "b"],
            ["facet": "genre", "name": "Thriller", "why": "c"],
            ["facet": "pace", "name": "Slow", "why": "d"], ["facet": "pace", "name": "Fast", "why": "e"],
            ["facet": "mood", "name": "Dreamy", "why": "f"], ["facet": "mood", "name": "dreamy", "why": "g"]
        ])
        let result = try XCTUnwrap(ClaudeTagging.parse(data))
        XCTAssertEqual(result.suggestions.filter { $0.tag.facet == .genre }.count, 2)
        XCTAssertEqual(result.suggestions.filter { $0.tag.facet == .pace }.count, 1)
        XCTAssertEqual(result.suggestions.filter { $0.tag.name.lowercased() == "dreamy" }.count, 1)
    }

    func testOnlyFourCustomTags() throws {
        let items = (1...7).map { ["facet": "theme", "name": "Custom idea \($0)", "why": "w"] }
        let result = try XCTUnwrap(ClaudeTagging.parse(response(items)))
        XCTAssertEqual(result.suggestions.count, 4)
    }

    func testRefusalAndGarbage() {
        XCTAssertEqual(ClaudeTagging.parse(response([], stop: "refusal"))?.refused, true)
        XCTAssertNil(ClaudeTagging.parse(Data("not json".utf8)))
        XCTAssertNil(ClaudeTagging.parse(Data(#"{"content":[{"type":"text","text":"hello"}]}"#.utf8)))
    }
}

