import SwiftUI
import SwiftData
import ConstellateCore

struct DiscoverView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Book.title) private var books: [Book]
    @State private var include: Set<TagRef> = []
    @State private var exclude: Set<TagRef> = []
    @State private var seedID: String?
    @State private var styleBias = 0.4
    @State private var showingPicker = false
    @State private var onlineResults: [OpenLibraryDoc] = []
    @State private var onlineState: LoadState = .idle
    @State private var didPickSeed = false

    private var seedBook: Book? {
        books.first { $0.fingerprintID == seedID }
    }

    private var results: [LinkedBook] {
        let candidates = books.filter { $0.status == .wantToRead || $0.status == .reading }.map(\.fingerprintID)
        let byID = Dictionary(books.map { ($0.fingerprintID, $0) }, uniquingKeysWith: { first, _ in first })
        return LibraryIndex.engine(for: books)
            .rank(include: include, exclude: exclude, seedID: seedID, candidates: candidates, styleBias: styleBias)
            .prefix(10)
            .compactMap { connection in byID[connection.id].map { LinkedBook(book: $0, connection: connection) } }
    }

    private var mixLabel: String {
        if styleBias < 0.34 { return "Mostly content: tropes, themes, setting" }
        if styleBias > 0.66 { return "Mostly style: prose, pace, mood" }
        return "A blend of content and style"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    wantedTags
                    seedPicker
                    slider
                    libraryResults
                    onlineSection
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
            .background { WarmBackground() }
            .navigationTitle("Discover")
            .navigationDestination(for: Book.self) { book in
                BookDetailView(book: book)
            }
            .sheet(isPresented: $showingPicker) {
                DiscoverTagPicker(include: $include, exclude: $exclude)
            }
            .onAppear(perform: pickStartingSeed)
            .task(id: autoSearchKey) {
                guard !autoSearchKey.isEmpty else { return }
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled else { return }
                await searchOnline()
            }
        }
    }

    private var wantedTags: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("I want something…")
                .font(.headline)
                .foregroundStyle(Theme.muted)
            GlassEffectContainer(spacing: 6) {
                FlowLayout(spacing: 6) {
                    ForEach(include.sorted(), id: \.self) { tag in
                        Button {
                            include.remove(tag)
                        } label: {
                            TagChip(tag: tag, mode: .include)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Wanted: \(tag.name). Tap to remove.")
                    }
                    ForEach(exclude.sorted(), id: \.self) { tag in
                        Button {
                            exclude.remove(tag)
                        } label: {
                            TagChip(tag: tag, mode: .exclude)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Not wanted: \(tag.name). Tap to remove.")
                    }
                    Button {
                        showingPicker = true
                    } label: {
                        Label("Tag", systemImage: "plus")
                            .font(.subheadline)
                            .foregroundStyle(Theme.ink)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                    }
                    .glassEffect(.regular.interactive(), in: .capsule)
                    .accessibilityLabel("Choose tags")
                }
            }
        }
    }

    private var seedPicker: some View {
        Menu {
            Button("No book") { seedID = nil }
            ForEach(books.filter { $0.status == .read || $0.status == .reading }) { book in
                Button(book.title) { seedID = book.fingerprintID }
            }
        } label: {
            HStack(spacing: 12) {
                if let seedBook {
                    BookCoverView(book: seedBook).frame(width: 32)
                } else {
                    Image(systemName: "book.closed")
                        .font(.title2)
                        .foregroundStyle(Theme.accent)
                        .frame(width: 32)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("MORE LIKE")
                        .font(.caption2.weight(.semibold))
                        .tracking(0.8)
                        .foregroundStyle(Theme.muted)
                    Text(seedBook?.title ?? "Pick a book you loved")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                }
                Spacer()
                Image(systemName: "chevron.up.chevron.down")
                    .font(.footnote)
                    .foregroundStyle(Theme.muted)
            }
            .glassCard(cornerRadius: 18)
        }
        .accessibilityLabel("More like \(seedBook?.title ?? "no book")")
    }

    private var slider: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Closer in content")
                Spacer()
                Text("Closer in style")
            }
            .font(.footnote)
            .foregroundStyle(Theme.muted)
            Slider(value: $styleBias, in: 0...1)
                .tint(Theme.accent)
                .accessibilityLabel("Content or style")
            Text(mixLabel)
                .font(.caption)
                .foregroundStyle(Theme.muted)
                .frame(maxWidth: .infinity)
        }
    }

    private var libraryResults: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("From your want-to-read").sectionTitleStyle()
            let found = results
            if found.isEmpty {
                Text(emptyMessage)
                    .font(.subheadline)
                    .foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .glassCard()
            } else {
                ForEach(found) { linked in
                    NavigationLink(value: linked.book) {
                        ConnectionRow(book: linked.book, connection: linked.connection, showAuthor: true)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var onlineSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("New to you").sectionTitleStyle()
            Button {
                Task { await searchOnline() }
            } label: {
                Label(onlineState == .loading ? "Looking…" : "Find books on Open Library", systemImage: "globe")
            }
            .buttonStyle(.glass)
            .foregroundStyle(Theme.ink)
            .disabled(searchSubjects.isEmpty || onlineState == .loading)
            if searchSubjects.isEmpty {
                Text("Uses your wanted tags, or the tags of the book you picked.")
                    .font(.caption)
                    .foregroundStyle(Theme.muted)
            }
            if case .failed(let message) = onlineState {
                Text(message).font(.footnote).foregroundStyle(Theme.accent)
            }
            ForEach(onlineResults) { doc in
                OnlineResultRow(doc: doc, inLibrary: isInLibrary(doc)) { status in
                    LibraryStore.addFromOpenLibrary(doc, status: status, in: context)
                }
            }
        }
    }

    /// Says why nothing matched, so an empty shelf and untagged books aren't mistaken for each other.
    private var emptyMessage: String {
        if include.isEmpty && seedID == nil {
            return "Pick a few tags or a book you loved, and the best matches from your shelves appear here."
        }
        let waiting = books.filter { $0.status == .wantToRead || $0.status == .reading }
        let more = searchSubjects.isEmpty ? "" : " New books from Open Library are below."
        if waiting.isEmpty {
            return "Your want-to-read shelf is empty, so there is nothing here to rank." + more
        }
        if waiting.allSatisfy({ $0.tags.isEmpty }) {
            return "The \(waiting.count) books on your want-to-read shelf have no tags yet. Tap ✦ on the Library tab to fill them in." + more
        }
        return "None of your \(waiting.count) want-to-read books share tags with this." + more
    }

    /// When the shelf has no match, the Open Library search runs by itself, once per choice of tags or book.
    private var autoSearchKey: String {
        guard !TagSuggestionService.isOffline, results.isEmpty else { return "" }
        return searchSubjects.joined(separator: "|")
    }

    private var searchSubjects: [String] {
        let chosen = include.filter { $0.facet != .pace }.sorted().map(\.name)
        if !chosen.isEmpty { return Array(chosen.prefix(3)) }
        guard let seedBook else { return [] }
        let strongest = seedBook.tagRefs.filter { [Facet.genre, .trope, .setting].contains($0.facet) }.sorted()
        return Array(strongest.prefix(2).map(\.name))
    }

    private func isInLibrary(_ doc: OpenLibraryDoc) -> Bool {
        books.contains { $0.openLibraryKey == doc.key || LibraryStore.sameBook($0, title: doc.title, authors: doc.authorName ?? []) }
    }

    private func pickStartingSeed() {
        guard !didPickSeed else { return }
        didPickSeed = true
        guard seedID == nil else { return }
        let favourite = books
            .filter { $0.status == .read && ($0.rating ?? 0) >= 4.5 }
            .max { ($0.rating ?? 0, $0.dateAdded) < ($1.rating ?? 0, $1.dateAdded) }
        seedID = favourite?.fingerprintID
    }

    private func searchOnline() async {
        onlineState = .loading
        do {
            onlineResults = try await OpenLibraryClient().search(subjects: searchSubjects)
            onlineState = .loaded
        } catch {
            onlineState = .failed("Couldn't reach Open Library. Check your connection and try again.")
        }
    }
}

/// Every tag, grouped by facet. Tap once to want it, twice to rule it out, a third time to clear it.
struct DiscoverTagPicker: View {
    @Binding var include: Set<TagRef>
    @Binding var exclude: Set<TagRef>
    @Environment(\.dismiss) private var dismiss

    private let facets: [Facet] = [.genre, .trope, .mood, .pace, .style, .setting, .theme]

    var body: some View {
        NavigationStack {
            List {
                ForEach(facets) { facet in
                    Section(facet.displayName) {
                        ForEach(TagVocabulary.standard.tags(in: facet), id: \.self) { tag in
                            Button {
                                cycle(tag)
                            } label: {
                                HStack {
                                    Text(tag.name).foregroundStyle(Theme.ink)
                                    Spacer()
                                    if include.contains(tag) {
                                        Image(systemName: "plus.circle.fill").foregroundStyle(Theme.accent)
                                    } else if exclude.contains(tag) {
                                        Image(systemName: "minus.circle.fill").foregroundStyle(Theme.muted)
                                    }
                                }
                            }
                            .accessibilityValue(include.contains(tag) ? "Wanted" : exclude.contains(tag) ? "Not wanted" : "")
                        }
                    }
                }
            }
            .navigationTitle("Choose tags")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Clear") {
                        include.removeAll()
                        exclude.removeAll()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func cycle(_ tag: TagRef) {
        if include.contains(tag) {
            include.remove(tag)
            exclude.insert(tag)
        } else if exclude.contains(tag) {
            exclude.remove(tag)
        } else {
            include.insert(tag)
        }
    }
}
