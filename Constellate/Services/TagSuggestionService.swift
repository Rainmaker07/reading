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
        let usedCommunity: Bool
        let usedClaude: Bool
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

            // Google Books fills the gap when Open Library has no description.
            if let url = GoogleBooksInfo.url(isbn: book.isbn, title: book.title, author: book.authors.first),
               (summary ?? "").isEmpty || subjects.isEmpty,
               let (data, _) = try? await URLSession.shared.data(from: url),
               let info = GoogleBooksInfo.parse(data, title: book.title) {
                if (summary ?? "").isEmpty { summary = info.description }
                subjects += info.categories
                if note != nil, !(summary ?? "").isEmpty || !subjects.isEmpty { note = nil }
            }
        }

        // What readers on Hardcover tagged it with, when the user has added a token.
        var community: [TagSuggestion] = []
        var readerTags: [String] = []
        var usedCommunity = false
        if !isOffline, HardcoverToken.isSet {
            do {
                if let found = try await HardcoverClient().tags(title: book.title, author: book.authors.first) {
                    community = CommunityTagger.suggestions(from: found)
                    readerTags = found.moods + found.genres + found.tags
                    usedCommunity = !community.isEmpty
                }
            } catch HardcoverClient.Failure.rejected {
                note = "Hardcover didn't accept the token. Check it under Library → ✦ Fill in tags."
            } catch {
                // Hardcover being down shouldn't hide the other suggestions.
            }
        }

        // Claude reads the book the way a librarian would; when it's on, it leads and the crude
        // keyword guesses stay out of the way.
        var claude: [TagSuggestion] = []
        var usedClaude = false
        if !isOffline, AnthropicKey.isSet {
            do {
                claude = try await ClaudeClient().tags(
                    title: book.title, authors: book.authors, year: book.year,
                    summary: summary, subjects: subjects, readerTags: readerTags
                )
                usedClaude = !claude.isEmpty
            } catch ClaudeClient.Failure.rejected {
                note = "Claude didn't accept the API key. Check it under Library → ✦ Fill in tags."
            } catch ClaudeClient.Failure.busy {
                note = "Claude is busy right now, so I used the free methods instead. Try again in a minute."
            } catch ClaudeClient.Failure.refused {
                note = "Claude declined to tag this one, so I used the free methods instead."
            } catch {
                note = "Couldn't get an answer from Claude, so I used the free methods instead."
            }
        }

        var lists: [[TagSuggestion]]
        if usedClaude {
            lists = [claude, community, SubjectTagger.suggestions(from: subjects)]
        } else {
            lists = [
                KeywordTagger.suggestions(in: [book.title, summary ?? ""].joined(separator: ". ")),
                SubjectTagger.suggestions(from: subjects),
                community
            ]
        }

        var usedModel = false
        if !isOffline, !usedClaude, OnDeviceTagModel.isAvailable {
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
        let merged = SuggestionMerger.merge(lists, excluding: excluded, limit: usedClaude ? 10 : 8)

        if merged.isEmpty && note == nil {
            if (summary ?? "").isEmpty && subjects.isEmpty && !usedCommunity && !usedClaude {
                note = "There's no description to read for this book yet, so nothing stood out."
            } else {
                note = "Nothing new stood out beyond the tags this book already has."
            }
        }
        return Outcome(suggestions: merged, summary: summary, openLibraryKey: key, usedModel: usedModel, usedCommunity: usedCommunity, usedClaude: usedClaude, note: note)
    }
}
