import SwiftUI
import SwiftData
import ConstellateCore

/// Where the app gets tags for books you never tagged: reader tags from Hardcover (needs a free token)
/// and a one-tap pass that suggests tags for the whole library.
struct FillInTagsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(sort: \Book.dateAdded) private var books: [Book]

    @State private var token = ""
    @State private var claudeKey = ""
    @State private var hasClaudeKey = AnthropicKey.isSet
    @AppStorage(ClaudeModel.storageKey) private var claudeModel = ClaudeModel.opus.rawValue
    @State private var hasToken = HardcoverToken.isSet
    @State private var running = false
    @State private var done = 0
    @State private var total = 0
    @State private var worker: Task<Void, Never>?
    @State private var finished = false
    @State private var confirmingAccept = false
    @State private var acceptedCount: Int?

    private var waiting: [Book] { books.filter { !$0.suggestionsChecked } }
    private var withSuggestions: Int { books.filter { !$0.suggestedTags.isEmpty }.count }
    private var pendingTags: Int { books.reduce(0) { $0 + $1.suggestedTags.count } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    claudeCard
                    suggestAllCard
                    acceptAllCard
                    hardcoverCard
                }
                .padding(20)
            }
            .background { WarmBackground() }
            .navigationTitle("Fill in tags")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") {
                        worker?.cancel()
                        dismiss()
                    }
                }
            }
        }
    }

    private var suggestAllCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Suggest for every book").sectionTitleStyle()
            Text("Reads each book's description and subjects online and leaves tag suggestions on its page. Nothing is added until you accept it.")
                .font(.subheadline)
                .foregroundStyle(Theme.muted)
            if running {
                ProgressView(value: Double(done), total: Double(max(total, 1)))
                    .tint(Theme.accent)
                Text("Book \(min(done + 1, total)) of \(total)")
                    .font(.footnote)
                    .foregroundStyle(Theme.muted)
                Button("Stop") { worker?.cancel() }
                    .buttonStyle(.glass)
                    .accessibilityIdentifier("stop-suggest-all")
            } else {
                Button {
                    start()
                } label: {
                    Label(waiting.isEmpty ? "All books checked" : "Suggest tags for \(waiting.count) books",
                          systemImage: "wand.and.stars")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.glassProminent)
                .tint(Theme.accent)
                .disabled(waiting.isEmpty)
                .accessibilityIdentifier("suggest-all-button")
                if finished || withSuggestions > 0 {
                    Text("\(withSuggestions) of \(books.count) books have suggestions waiting on their pages.")
                        .font(.footnote)
                        .foregroundStyle(Theme.muted)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard()
    }

    private var claudeCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Claude").sectionTitleStyle()
            Text("Claude reads each book the way a librarian would and suggests moods, tropes, themes and style, with a short reason for each. It is far better than the free keyword guesses. It needs an Anthropic API key from console.anthropic.com (separate from a claude.ai chat plan, billed per use). Each book's title, author and description are sent to Anthropic.")
                .font(.subheadline)
                .foregroundStyle(Theme.muted)
            if hasClaudeKey {
                Label("Key saved. Claude is on.", systemImage: "checkmark.seal.fill")
                    .font(.subheadline)
                    .foregroundStyle(Theme.accent)
                Picker("Model", selection: $claudeModel) {
                    ForEach(ClaudeModel.allCases) { model in
                        Text("\(model.title) (\(model.costNote))").tag(model.rawValue)
                    }
                }
                .pickerStyle(.menu)
                .tint(Theme.accent)
                .accessibilityIdentifier("claude-model-picker")
                Button("Remove key", role: .destructive) {
                    AnthropicKey.remove()
                    hasClaudeKey = false
                }
                .buttonStyle(.glass)
            } else {
                SecureField("Paste your Anthropic API key", text: $claudeKey)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .textContentType(.password)
                    .padding(12)
                    .background(.white.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
                    .accessibilityIdentifier("claude-key-field")
                Button("Save key") {
                    AnthropicKey.save(claudeKey)
                    claudeKey = ""
                    hasClaudeKey = AnthropicKey.isSet
                }
                .buttonStyle(.glass)
                .disabled(claudeKey.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard()
    }

    private var acceptAllCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Accept suggestions").sectionTitleStyle()
            if let acceptedCount {
                Label("Added \(acceptedCount) tags", systemImage: "checkmark.circle.fill")
                    .font(.subheadline)
                    .foregroundStyle(Theme.accent)
            }
            if pendingTags > 0 {
                Text("\(pendingTags) suggested tags are waiting on \(withSuggestions) books. Suggestions don't count for the Map or Discover until they are accepted.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.muted)
                Button {
                    confirmingAccept = true
                } label: {
                    Label("Accept all \(pendingTags) tags", systemImage: "checkmark.circle")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.glass)
                .foregroundStyle(Theme.ink)
                .accessibilityIdentifier("accept-everything-button")
            } else if acceptedCount == nil {
                Text("Nothing waiting. Run the suggestions above first.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.muted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard()
        .confirmationDialog(
            "Add \(pendingTags) tags to \(withSuggestions) books?",
            isPresented: $confirmingAccept,
            titleVisibility: .visible
        ) {
            Button("Accept all") { acceptEverything() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("You can still remove any tag from a book's page.")
        }
    }

    private func acceptEverything() {
        var added = 0
        for book in books {
            for tag in book.suggestedTags {
                LibraryStore.add(tag, to: book, in: context)
                added += 1
            }
        }
        try? context.save()
        acceptedCount = added
    }

    private var hardcoverCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Hardcover reader tags").sectionTitleStyle()
            Text("Hardcover is a free book site where readers tag moods, genres and content warnings. Make an account, open its settings to find your API token, and paste it here. It stays in this phone's Keychain.")
                .font(.subheadline)
                .foregroundStyle(Theme.muted)
            if hasToken {
                Label("Token saved", systemImage: "checkmark.seal.fill")
                    .font(.subheadline)
                    .foregroundStyle(Theme.accent)
                Button("Remove token", role: .destructive) {
                    HardcoverToken.remove()
                    hasToken = false
                }
                .buttonStyle(.glass)
            } else {
                SecureField("Paste your Hardcover token", text: $token)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .textContentType(.password)
                    .padding(12)
                    .background(.white.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
                    .accessibilityIdentifier("hardcover-token-field")
                Button("Save token") {
                    HardcoverToken.save(token)
                    token = ""
                    hasToken = HardcoverToken.isSet
                }
                .buttonStyle(.glass)
                .disabled(token.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard()
    }

    private func start() {
        let queue = waiting
        total = queue.count
        done = 0
        running = true
        finished = false
        worker = Task {
            for book in queue {
                if Task.isCancelled { break }
                let outcome = await TagSuggestionService.suggest(for: book)
                if (book.summary ?? "").isEmpty, let found = outcome.summary { book.summary = found }
                if book.openLibraryKey == nil { book.openLibraryKey = outcome.openLibraryKey }
                LibraryStore.setSuggestions(outcome.suggestions, for: book)
                book.suggestionsChecked = true
                try? context.save()
                done += 1
                // Hardcover allows about one request a second; be gentle with the other sites too.
                if !TagSuggestionService.isOffline { try? await Task.sleep(for: .seconds(1.2)) }
            }
            running = false
            finished = true
        }
    }
}
