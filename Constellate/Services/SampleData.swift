import Foundation
import SwiftData
import ConstellateCore

/// A small starter library, used for the UI tests and offered on an empty Library screen.
@MainActor
enum SampleData {
    struct Entry {
        let title: String
        let author: String
        let year: Int
        let pages: Int
        let status: ReadingStatus
        let rating: Double?
        let hue: Double
        let daysAgo: Int
        let tags: [TagRef]
        var currentPage: Int? = nil
        var suggested: [TagRef] = []
        var summary: String? = nil
    }

    static let entries: [Entry] = [
        Entry(title: "The Night Circus", author: "Erin Morgenstern", year: 2011, pages: 512, status: .read, rating: 4.5, hue: 0.62, daysAgo: 1,
              tags: [g("Fantasy"), g("Historical fiction"), t("Rivals to lovers"), t("Magical contest"), m("Dreamy"), m("Mysterious"),
                     m("Atmospheric"), p("Slow"), s("Lyrical prose"), s("Non-linear"), s("Multiple POV"), place("Victorian era"), place("Circus")],
              suggested: [m("Bittersweet"), m("Romantic")]),
        Entry(title: "Piranesi", author: "Susanna Clarke", year: 2020, pages: 245, status: .reading, rating: nil, hue: 0.58, daysAgo: 0,
              tags: [g("Fantasy"), t("Unreliable narrator"), m("Dreamy"), m("Mysterious"), m("Reflective"), p("Slow"), s("Lyrical prose"),
                     s("First person"), place("Labyrinth")],
              currentPage: 159,
              summary: "A man lives alone in an endless house of statues and tides, filling his journals with careful observations, until a stranger arrives and the truth about his own memory begins to unravel."),
        Entry(title: "The Starless Sea", author: "Erin Morgenstern", year: 2019, pages: 498, status: .read, rating: 3.5, hue: 0.75, daysAgo: 20,
              tags: [g("Fantasy"), t("Stories within stories"), t("Secret society"), m("Dreamy"), m("Mysterious"), m("Atmospheric"), p("Slow"),
                     s("Lyrical prose"), s("Non-linear"), s("Multiple POV"), place("Library")]),
        Entry(title: "Circe", author: "Madeline Miller", year: 2018, pages: 393, status: .read, rating: 4, hue: 0.02, daysAgo: 35,
              tags: [g("Fantasy"), t("Retelling"), m("Reflective"), m("Emotional"), m("Atmospheric"), p("Medium"), s("Lyrical prose"),
                     s("First person"), place("Ancient world")]),
        Entry(title: "Legends & Lattes", author: "Travis Baldree", year: 2022, pages: 296, status: .read, rating: 4, hue: 0.09, daysAgo: 50,
              tags: [g("Cozy fantasy"), g("Fantasy"), t("Found family"), t("Small town"), m("Cozy"), m("Lighthearted"), m("Relaxing"),
                     p("Medium"), s("Character-driven"), place("Secondary world")]),
        Entry(title: "A Psalm for the Wild-Built", author: "Becky Chambers", year: 2021, pages: 160, status: .read, rating: 4.5, hue: 0.30, daysAgo: 70,
              tags: [g("Science fiction"), t("Robot companion"), t("Unlikely friendship"), m("Cozy"), m("Hopeful"), m("Reflective"), p("Medium"),
                     s("Character-driven"), place("Forest")]),
        Entry(title: "Project Hail Mary", author: "Andy Weir", year: 2021, pages: 476, status: .read, rating: 5, hue: 0.08, daysAgo: 90,
              tags: [g("Science fiction"), t("Unlikely friendship"), t("Snarky narrator"), m("Funny"), m("Adventurous"), m("Hopeful"), m("Tense"),
                     p("Fast"), s("First person"), s("Witty"), place("Space")]),
        Entry(title: "The Long Way to a Small, Angry Planet", author: "Becky Chambers", year: 2014, pages: 518, status: .read, rating: 4.5, hue: 0.55, daysAgo: 120,
              tags: [g("Science fiction"), t("Found family"), t("Ensemble cast"), m("Hopeful"), m("Lighthearted"), m("Cozy"), p("Medium"),
                     s("Character-driven"), s("Multiple POV"), place("Space")]),
        Entry(title: "Jonathan Strange & Mr Norrell", author: "Susanna Clarke", year: 2004, pages: 782, status: .wantToRead, rating: nil, hue: 0.05, daysAgo: 5,
              tags: [g("Fantasy"), g("Historical fiction"), t("Rivals to lovers"), m("Atmospheric"), m("Funny"), p("Slow"), s("Witty"),
                     s("Descriptive"), place("Regency era"), place("Alternate history")]),
        Entry(title: "All Systems Red", author: "Martha Wells", year: 2017, pages: 144, status: .wantToRead, rating: nil, hue: 0.93, daysAgo: 6,
              tags: [g("Science fiction"), t("Snarky narrator"), t("Found family"), t("Robot companion"), m("Funny"), m("Adventurous"), p("Fast"),
                     s("First person"), s("Witty"), place("Space")]),
        Entry(title: "The Ten Thousand Doors of January", author: "Alix E. Harrow", year: 2019, pages: 374, status: .wantToRead, rating: nil, hue: 0.03, daysAgo: 7,
              tags: [g("Fantasy"), g("Historical fiction"), t("Portal fantasy"), t("Stories within stories"), t("Coming of age"), m("Dreamy"),
                     m("Adventurous"), m("Hopeful"), p("Medium"), s("Lyrical prose"), place("Alternate history")]),
        Entry(title: "Record of a Spaceborn Few", author: "Becky Chambers", year: 2018, pages: 359, status: .wantToRead, rating: nil, hue: 0.11, daysAgo: 8,
              tags: [g("Science fiction"), t("Ensemble cast"), m("Reflective"), m("Hopeful"), m("Cozy"), p("Slow"), s("Character-driven"),
                     s("Multiple POV"), place("Space station")])
    ]

    static func insert(into context: ModelContext) {
        let now = Date()
        for entry in entries {
            let added = Calendar.current.date(byAdding: .day, value: -entry.daysAgo, to: now) ?? now
            let book = Book(
                title: entry.title,
                authors: [entry.author],
                status: entry.status,
                year: entry.year,
                pageCount: entry.pages,
                rating: entry.rating,
                dateAdded: added,
                dateFinished: entry.status == .read ? added : nil
            )
            book.coverHue = entry.hue
            book.currentPage = entry.currentPage
            book.summary = entry.summary
            book.suggestedTagKeys = entry.suggested.map(\.key)
            context.insert(book)
            for ref in entry.tags {
                LibraryStore.add(ref, to: book, in: context)
            }
        }
        try? context.save()
    }

    private static func g(_ name: String) -> TagRef { TagRef(.genre, name) }
    private static func t(_ name: String) -> TagRef { TagRef(.trope, name) }
    private static func m(_ name: String) -> TagRef { TagRef(.mood, name) }
    private static func p(_ name: String) -> TagRef { TagRef(.pace, name) }
    private static func s(_ name: String) -> TagRef { TagRef(.style, name) }
    private static func place(_ name: String) -> TagRef { TagRef(.setting, name) }
}
