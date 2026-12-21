import SwiftUI
import SwiftData
import PhotosUI
import ConstellateCore

struct BookDetailView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Bindable var book: Book
    @Query private var allBooks: [Book]
    @State private var addingFacet: Facet?
    @State private var suggesting = false
    @State private var suggestionStatus: String?
    @State private var pickingCover = false
    @State private var pickedPhoto: PhotosPickerItem?

    private var connections: [LinkedBook] {
        let byID = Dictionary(allBooks.map { ($0.fingerprintID, $0) }, uniquingKeysWith: { first, _ in first })
        return LibraryIndex.engine(for: allBooks)
            .connections(for: book.fingerprintID, limit: 5)
            .compactMap { connection in byID[connection.id].map { LinkedBook(book: $0, connection: connection) } }
    }

    private var facetsToShow: [Facet] {
        let used = Set(book.tagRefs.map(\.facet))
        return Facet.allCases.filter { Facet.primary.contains($0) || used.contains($0) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header
                if book.status == .reading, let pages = book.pageCount, pages > 0 {
                    progress(pages: pages)
                }
                tagSection
                suggestionSection
                connectionSection
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 120)
        }
        .background { WarmBackground() }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Choose cover from photos", systemImage: "photo") {
                        pickingCover = true
                    }
                    if book.customCoverData != nil {
                        Button("Use the automatic cover", systemImage: "arrow.uturn.backward") {
                            book.customCoverData = nil
                            try? context.save()
                        }
                    }
                    Button("Remove from library", systemImage: "trash", role: .destructive) {
                        context.delete(book)
                        try? context.save()
                        dismiss()
                    }
                } label: {
                    Image(systemName: "ellipsis")
                }
                .accessibilityLabel("More options")
            }
        }
        .photosPicker(isPresented: $pickingCover, selection: $pickedPhoto, matching: .images)
        .onChange(of: pickedPhoto) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self),
                   let cover = CoverService.prepareCustomCover(data) {
                    book.customCoverData = cover
                    try? context.save()
                }
                pickedPhoto = nil
            }
        }
        .sheet(item: $addingFacet) { facet in
            TagPickerSheet(facet: facet, existing: book.tagRefs) { ref in
                LibraryStore.add(ref, to: book, in: context)
            }
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 16) {
            BookCoverView(book: book).frame(width: 96)
                .onTapGesture { pickingCover = true }
                .accessibilityIdentifier("book-cover")
            VStack(alignment: .leading, spacing: 6) {
                Text(book.title)
                    .font(Theme.serif(.title2))
                    .foregroundStyle(Theme.ink)
                Text(details)
                    .font(.subheadline)
                    .foregroundStyle(Theme.muted)
                StarRating(rating: book.rating, size: 18) { stars in
                    book.rating = book.rating == stars ? nil : stars
                }
                Picker("Shelf", selection: $book.status) {
                    ForEach(ReadingStatus.allCases) { status in
                        Text(status.shortName).tag(status)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.top, 4)
            }
        }
        .padding(.top, 8)
    }

    private var details: String {
        var parts = [book.authorLine]
        if let year = book.year { parts.append(String(year)) }
        if let pages = book.pageCount { parts.append("\(pages) pp") }
        return parts.joined(separator: " · ")
    }

    private func progress(pages: Int) -> some View {
        let current = min(max(book.currentPage ?? 0, 0), pages)
        return VStack(alignment: .leading, spacing: 8) {
            ProgressView(value: Double(current), total: Double(pages)).tint(Theme.accent)
            Stepper(value: Binding(
                get: { book.currentPage ?? 0 },
                set: { book.currentPage = min(max($0, 0), pages) }
            ), in: 0...pages, step: 10) {
                Text("Page \(current) of \(pages)")
                    .font(.subheadline)
                    .foregroundStyle(Theme.ink)
            }
        }
        .glassCard()
    }

    private var tagSection: some View {
        GlassEffectContainer(spacing: 6) {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(facetsToShow) { facet in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(facet.displayName.uppercased())
                            .font(.caption2.weight(.semibold))
                            .tracking(0.8)
                            .foregroundStyle(Theme.muted)
                            .frame(width: 74, alignment: .leading)
                        FlowLayout(spacing: 6) {
                            ForEach(book.tags(in: facet), id: \.self) { tag in
                                TagChip(tag: tag)
                                    .contextMenu {
                                        Button("Remove \(tag.name)", systemImage: "minus.circle", role: .destructive) {
                                            LibraryStore.remove(tag, from: book)
                                        }
                                    }
                            }
                            Button {
                                addingFacet = facet
                            } label: {
                                Image(systemName: "plus")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(Theme.muted)
                                    .frame(width: 30, height: 30)
                            }
                            .glassEffect(.regular.interactive(), in: .circle)
                            .accessibilityLabel("Add \(facet.displayName.lowercased()) tag")
                        }
                    }
                }
            }
        }
    }

    private var suggestionSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Suggested tags", systemImage: "sparkles")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.muted)
                Spacer()
                if book.suggestedTags.count > 1 {
                    Button("Accept all") {
                        for tag in book.suggestedTags {
                            LibraryStore.add(tag, to: book, in: context)
                        }
                    }
                    .font(.subheadline)
                    .foregroundStyle(Theme.accent)
                    .accessibilityIdentifier("accept-all-button")
                }
                Button {
                    Task { await suggestTags() }
                } label: {
                    if suggesting {
                        ProgressView().frame(width: 18, height: 18)
                    } else {
                        Label("Suggest", systemImage: "wand.and.stars")
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                            .fixedSize()
                    }
                }
                .buttonStyle(.glass)
                .foregroundStyle(Theme.ink)
                .disabled(suggesting)
                .accessibilityLabel("Suggest tags")
                .accessibilityIdentifier("suggest-tags-button")
            }

            ForEach(book.suggestedTags, id: \.self) { tag in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 10) {
                        TagChip(tag: tag)
                        Text(tag.facet.displayName)
                            .font(.caption)
                            .foregroundStyle(Theme.muted)
                        Spacer()
                        Button {
                            LibraryStore.add(tag, to: book, in: context)
                        } label: {
                            Image(systemName: "checkmark").frame(width: 22, height: 22)
                        }
                        .buttonStyle(.glassProminent)
                        .tint(Theme.accent)
                        .accessibilityLabel("Accept \(tag.name)")
                        Button {
                            LibraryStore.dismissSuggestion(tag, for: book)
                        } label: {
                            Image(systemName: "xmark").frame(width: 22, height: 22)
                        }
                        .buttonStyle(.glass)
                        .foregroundStyle(Theme.ink)
                        .accessibilityLabel("Reject \(tag.name)")
                    }
                    if let reason = book.reason(for: tag) {
                        Text(reason)
                            .font(.caption)
                            .foregroundStyle(Theme.muted)
                    }
                }
            }

            if book.suggestedTags.isEmpty && suggestionStatus == nil {
                Text("Tap Suggest to read this book's description and look for tropes, moods and style.")
                    .font(.footnote)
                    .foregroundStyle(Theme.muted)
            }
            if let suggestionStatus {
                Text(suggestionStatus)
                    .font(.footnote)
                    .foregroundStyle(Theme.muted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard()
    }

    private func suggestTags() async {
        suggesting = true
        let outcome = await TagSuggestionService.suggest(for: book)
        if (book.summary ?? "").isEmpty, let found = outcome.summary {
            book.summary = found
        }
        if book.openLibraryKey == nil {
            book.openLibraryKey = outcome.openLibraryKey
        }
        LibraryStore.setSuggestions(outcome.suggestions, for: book)
        book.suggestionsChecked = true

        var lines: [String] = []
        if let note = outcome.note { lines.append(note) }
        if !outcome.suggestions.isEmpty {
            var parts = outcome.usedClaude
                ? "Read by Claude"
                : outcome.usedModel
                    ? "Read with the on-device model and the description"
                    : "Read from the description and subjects"
            if outcome.usedCommunity { parts += ", plus what Hardcover readers tagged" }
            lines.append(parts + (outcome.usedModel || outcome.usedClaude ? "." : ". The on-device model isn't available here."))
        }
        suggestionStatus = lines.isEmpty ? nil : lines.joined(separator: " ")
        suggesting = false
    }

    private var connectionSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Connected books").sectionTitleStyle()
            let found = connections
            if found.isEmpty {
                Text("Add a few tags and books that share them will show up here, with the reasons.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .glassCard()
            } else {
                ForEach(found) { linked in
                    NavigationLink(value: linked.book) {
                        ConnectionRow(book: linked.book, connection: linked.connection)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

struct TagPickerSheet: View {
    let facet: Facet
    let existing: Set<TagRef>
    let onPick: (TagRef) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var trimmed: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var options: [TagRef] {
        let all = TagVocabulary.standard.tags(in: facet)
        guard !trimmed.isEmpty else { return all }
        return all.filter { $0.name.localizedCaseInsensitiveContains(trimmed) }
    }

    var body: some View {
        NavigationStack {
            List {
                if !trimmed.isEmpty && !options.contains(where: { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }) {
                    Button("Add “\(trimmed)”") {
                        pick(TagVocabulary.standard.normalizeOrCustom(trimmed, preferring: facet) ?? TagRef(facet, trimmed))
                    }
                }
                ForEach(options, id: \.self) { ref in
                    Button {
                        pick(ref)
                    } label: {
                        HStack {
                            Text(ref.name).foregroundStyle(Theme.ink)
                            Spacer()
                            if existing.contains(ref) {
                                Image(systemName: "checkmark").foregroundStyle(Theme.accent)
                            }
                        }
                    }
                    .disabled(existing.contains(ref))
                }
            }
            .searchable(text: $query, prompt: "Search or make a tag")
            .navigationTitle("Add \(facet.displayName.lowercased())")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func pick(_ ref: TagRef) {
        onPick(ref)
        dismiss()
    }
}
