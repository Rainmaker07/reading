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
