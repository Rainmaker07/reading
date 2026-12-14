import Foundation
import ConstellateCore

/// Works out which tags might fit a book:
/// 1. fetch its description and subjects from Open Library (once, then keep them),
/// 2. look for telltale phrases in the description and read the subject headings,
/// 3. ask the on-device model, when there is one, to choose from the allowed tags,
/// 4. merge it all, leaving out tags the book already has or that were turned down.
@MainActor
enum TagSuggestionService {
    struct Outcome {
        let suggestions: [TagSuggestion]
        let summary: String?
        let openLibraryKey: String?
        let usedModel: Bool
        let note: String?
    }

    /// The UI test runs with sample data and no network, so it must not wait on either.
    static var isOffline: Bool {
        ProcessInfo.processInfo.arguments.contains("-UITestSampleData")
    }

    static func suggest(for book: Book) async -> Outcome {
        var summary = book.summary
        var key = book.openLibraryKey
        var subjects: [String] = []
        var note: String?

        if !isOffline {
            let client = OpenLibraryClient()
            do {
                if key == nil {
                    key = try await client.findWork(title: book.title, authors: book.authors)?.key
                }
                if let workKey = key {
                    let work = try await client.work(forKey: workKey)
                    if (summary ?? "").isEmpty { summary = work.cleanSummary }
                    subjects = work.subjects ?? []
                }
            } catch {
                note = "Couldn't reach Open Library, so I only used what's already saved on this book."
            }
        }

        var lists: [[TagSuggestion]] = [
            KeywordTagger.suggestions(in: [book.title, summary ?? ""].joined(separator: ". ")),
            SubjectTagger.suggestions(from: subjects)
        ]

        var usedModel = false
        if !isOffline, OnDeviceTagModel.isAvailable {
            let request = SuggestionPrompt(
                title: book.title, authors: book.authors, year: book.year, summary: summary, subjects: subjects
            )
            if let reply = try? await OnDeviceTagModel.reply(instructions: request.instructions, prompt: request.prompt) {
                let picked = ModelReplyParser.parse(reply)
                lists.append(picked.map {
                    TagSuggestion(tag: $0, confidence: 0.6, reason: "Suggested by the on-device model", sources: [.model])
                })
                usedModel = true
            }
        }

        var excluded = book.tagRefs.union(book.dismissedTagKeys.compactMap { TagRef(key: $0) })
        if book.tagRefs.contains(where: { $0.facet == .pace }) {
            excluded.formUnion(TagVocabulary.standard.tags(in: .pace))
        }
        let merged = SuggestionMerger.merge(lists, excluding: excluded)

        if merged.isEmpty && note == nil {
            if (summary ?? "").isEmpty && subjects.isEmpty {
                note = "There's no description to read for this book yet, so nothing stood out."
            } else {
                note = "Nothing new stood out beyond the tags this book already has."
            }
        }
        return Outcome(suggestions: merged, summary: summary, openLibraryKey: key, usedModel: usedModel, note: note)
    }
}
