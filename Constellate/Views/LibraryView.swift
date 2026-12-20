import SwiftUI
import SwiftData
import UniformTypeIdentifiers
import ConstellateCore

struct LibraryView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Book.dateAdded, order: .reverse) private var books: [Book]
    @State private var shelf: ReadingStatus = .read
    @State private var showingImporter = false
    @State private var showingManualAdd = false
    @State private var showingIcons = false
    @State private var showingFill = false
    @State private var importMessage: String?

    private var shelfBooks: [Book] {
        books.filter { $0.status == shelf }
    }

    private var counts: [ReadingStatus: Int] {
        Dictionary(grouping: books, by: \.status).mapValues(\.count)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if books.isEmpty {
                        EmptyLibraryView(
                            onImport: { showingImporter = true },
                            onAdd: { showingManualAdd = true },
                            onSample: { SampleData.insert(into: context) }
                        )
                    } else {
                        if let current = books.first(where: { $0.status == .reading }) {
                            NavigationLink(value: current) {
                                CurrentlyReadingCard(book: current)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("current-\(current.title)")
                        }
                        ShelfPicker(selection: $shelf, counts: counts)
                        Text(shelf == .read ? "Recently read" : shelf.displayName)
                            .sectionTitleStyle()
                        if shelfBooks.isEmpty {
                            Text("Nothing on this shelf yet.")
                                .foregroundStyle(Theme.muted)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .glassCard()
                        } else {
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 3), spacing: 18) {
                                ForEach(shelfBooks) { book in
                                    NavigationLink(value: book) {
                                        BookGridItem(book: book)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityIdentifier("book-\(book.title)")
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
            .background { WarmBackground() }
            .navigationTitle("Library")
            .navigationDestination(for: Book.self) { book in
                BookDetailView(book: book)
            }
            .task(id: books.count) {
                await CoverService.resolveMissing(in: books, context: context)
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showingIcons = true
                    } label: {
                        Image(systemName: "paintpalette")
                    }
                    .accessibilityLabel("Choose app icon")
                    .accessibilityIdentifier("app-icon-button")
                }
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showingFill = true
                    } label: {
                        Image(systemName: "sparkles")
                    }
                    .accessibilityLabel("Fill in tags")
                    .accessibilityIdentifier("fill-in-tags-button")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("Add a book by hand", systemImage: "square.and.pencil") { showingManualAdd = true }
                        Button("Import StoryGraph or Goodreads", systemImage: "square.and.arrow.down") { showingImporter = true }
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Add books")
                }
            }
            .sheet(isPresented: $showingManualAdd) {
                AddBookManuallyView()
            }
            .sheet(isPresented: $showingFill) {
                FillInTagsView()
            }
            .sheet(isPresented: $showingIcons) {
                AppIconPickerView()
            }
            .fileImporter(
                isPresented: $showingImporter,
                allowedContentTypes: [.commaSeparatedText, .plainText, .text]
            ) { result in
                handleImport(result)
            }
            .alert("Import", isPresented: Binding(
                get: { importMessage != nil },
                set: { if !$0 { importMessage = nil } }
            )) {
                Button("OK", role: .cancel) { importMessage = nil }
            } message: {
                Text(importMessage ?? "")
            }
        }
    }

    private func handleImport(_ result: Result<URL, Error>) {
        switch result {
        case .failure(let error):
            importMessage = error.localizedDescription
        case .success(let url):
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                let data = try Data(contentsOf: url)
                let summary = try LibraryStore.importCSV(String(decoding: data, as: UTF8.self), into: context)
                var message = "Added \(summary.added) book\(summary.added == 1 ? "" : "s") from \(summary.source.rawValue)."
                if summary.alreadyThere > 0 { message += " \(summary.alreadyThere) were already in your library." }
                if summary.skipped > 0 { message += " \(summary.skipped) rows couldn't be read." }
                importMessage = message
            } catch {
                importMessage = error.localizedDescription
            }
        }
    }
}

private struct EmptyLibraryView: View {
    let onImport: () -> Void
    let onAdd: () -> Void
    let onSample: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Image(systemName: "books.vertical")
                .font(.system(size: 40))
                .foregroundStyle(Theme.accent)
            Text("Your shelves are waiting")
                .font(Theme.serif(.title2))
                .foregroundStyle(Theme.ink)
            Text("Bring in your history from StoryGraph or Goodreads, find a book with Search, or start with a few sample books to see how connections work.")
                .foregroundStyle(Theme.muted)
            Button("Import a library export", systemImage: "square.and.arrow.down", action: onImport)
                .buttonStyle(.glassProminent)
                .tint(Theme.accent)
            HStack {
                Button("Add by hand", action: onAdd).buttonStyle(.glass)
                Button("Try sample books", action: onSample).buttonStyle(.glass)
            }
            .foregroundStyle(Theme.ink)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(cornerRadius: 26)
        .padding(.top, 12)
    }
}

private struct CurrentlyReadingCard: View {
    let book: Book

    var body: some View {
        HStack(spacing: 14) {
            BookCoverView(book: book).frame(width: 64)
            VStack(alignment: .leading, spacing: 4) {
                Text("CURRENTLY READING")
                    .font(.caption2.weight(.semibold))
                    .tracking(1)
                    .foregroundStyle(Theme.muted)
                Text(book.title)
                    .font(Theme.serif(.title3))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(2)
                Text(book.authorLine)
                    .font(.subheadline)
                    .foregroundStyle(Theme.muted)
                if let pages = book.pageCount, pages > 0 {
                    let current = min(max(book.currentPage ?? 0, 0), pages)
                    ProgressView(value: Double(current), total: Double(pages))
                        .tint(Theme.accent)
                        .padding(.top, 4)
                    Text("p. \(current) of \(pages) · \(current * 100 / pages)%")
                        .font(.caption)
                        .foregroundStyle(Theme.muted)
                }
            }
            Spacer(minLength: 0)
        }
        .glassCard(cornerRadius: 24)
    }
}

private struct ShelfPicker: View {
    @Binding var selection: ReadingStatus
    let counts: [ReadingStatus: Int]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    ForEach(ReadingStatus.allCases) { status in
                        let label = "\(status.shortName) \(counts[status] ?? 0)"
                        if selection == status {
                            Button(label) { selection = status }
                                .buttonStyle(.glassProminent)
                                .tint(Theme.accent)
                        } else {
                            Button(label) { selection = status }
                                .buttonStyle(.glass)
                                .foregroundStyle(Theme.ink)
                        }
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .scrollClipDisabled()
    }
}

private struct BookGridItem: View {
    let book: Book

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            BookCoverView(book: book)
            Text(book.title)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
            if book.rating != nil {
                StarRating(rating: book.rating, size: 10)
            }
        }
    }
}

struct AddBookManuallyView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var author = ""
    @State private var pages = ""
    @State private var year = ""
    @State private var status: ReadingStatus = .wantToRead

    var body: some View {
        NavigationStack {
            Form {
                Section("Book") {
                    TextField("Title", text: $title)
                    TextField("Author", text: $author)
                    TextField("Pages", text: $pages).keyboardType(.numberPad)
                    TextField("Year", text: $year).keyboardType(.numberPad)
                }
                Section("Shelf") {
                    Picker("Shelf", selection: $status) {
                        ForEach(ReadingStatus.allCases) { status in
                            Text(status.displayName).tag(status)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }
            }
            .scrollContentBackground(.hidden)
            .background { WarmBackground() }
            .navigationTitle("Add a book")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") { save() }
                        .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }

    private func save() {
        let authors = author.trimmingCharacters(in: .whitespaces).isEmpty ? [] : [author.trimmingCharacters(in: .whitespaces)]
        let book = Book(
            title: title.trimmingCharacters(in: .whitespaces),
            authors: authors,
            status: status,
            year: Int(year),
            pageCount: Int(pages)
        )
        context.insert(book)
        try? context.save()
        dismiss()
    }
}
