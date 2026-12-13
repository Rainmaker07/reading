import SwiftUI
import SwiftData
import VisionKit
import Vision
import ConstellateCore

struct SearchBooksView: View {
    @Environment(\.modelContext) private var context
    @Query private var books: [Book]
    @State private var query = ""
    @State private var results: [OpenLibraryDoc] = []
    @State private var state: LoadState = .idle
    @State private var showingScanner = false
    @State private var showingManualAdd = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if query.trimmingCharacters(in: .whitespaces).isEmpty {
                        tips
                    } else {
                        switch state {
                        case .loading:
                            ProgressView().frame(maxWidth: .infinity).padding(.top, 40)
                        case .failed(let message):
                            Text(message).foregroundStyle(Theme.muted).glassCard()
                        default:
                            if results.isEmpty && state == .loaded {
                                Text("No books found for “\(query)”.").foregroundStyle(Theme.muted).glassCard()
                            }
                        }
                        ForEach(results) { doc in
                            OnlineResultRow(doc: doc, inLibrary: isInLibrary(doc)) { status in
                                LibraryStore.addFromOpenLibrary(doc, status: status, in: context)
                            }
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
            .background { WarmBackground() }
            .navigationTitle("Find books")
            .searchable(text: $query, prompt: "Title, author or ISBN")
            .task(id: query) {
                await search()
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingScanner = true
                    } label: {
                        Image(systemName: "barcode.viewfinder")
                    }
                    .accessibilityLabel("Scan a barcode")
                }
            }
            .sheet(isPresented: $showingScanner) {
                BarcodeScannerSheet { code in
                    query = code
                }
            }
            .sheet(isPresented: $showingManualAdd) {
                AddBookManuallyView()
            }
        }
    }

    private var tips: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Search Open Library by title, author or ISBN, or scan the barcode on the back of a book.")
                .foregroundStyle(Theme.muted)
            HStack {
                Button("Scan a barcode", systemImage: "barcode.viewfinder") { showingScanner = true }
                    .buttonStyle(.glassProminent)
                    .tint(Theme.accent)
                Button("Add by hand") { showingManualAdd = true }
                    .buttonStyle(.glass)
                    .foregroundStyle(Theme.ink)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard()
        .padding(.top, 8)
    }

    private func isInLibrary(_ doc: OpenLibraryDoc) -> Bool {
        books.contains { $0.openLibraryKey == doc.key || LibraryStore.sameBook($0, title: doc.title, authors: doc.authorName ?? []) }
    }

    private func search() async {
        let text = query.trimmingCharacters(in: .whitespaces)
        guard text.count >= 3 else {
            results = []
            state = .idle
            return
        }
        do {
            try await Task.sleep(for: .milliseconds(400))
        } catch {
            return
        }
        state = .loading
        do {
            let found = try await OpenLibraryClient().search(text)
            guard !Task.isCancelled else { return }
            results = found
            state = .loaded
        } catch {
            guard !Task.isCancelled else { return }
            state = .failed("Couldn't reach Open Library. Check your connection and try again.")
        }
    }
}

struct BarcodeScannerSheet: View {
    let onCode: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if DataScannerViewController.isSupported && DataScannerViewController.isAvailable {
                    BarcodeScannerView { code in
                        onCode(code)
                        dismiss()
                    }
                    .ignoresSafeArea()
                } else {
                    ContentUnavailableView(
                        "Scanning isn't available",
                        systemImage: "barcode.viewfinder",
                        description: Text("This device can't scan barcodes. Type the ISBN into search instead.")
                    )
                }
            }
            .navigationTitle("Scan a barcode")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }
}

struct BarcodeScannerView: UIViewControllerRepresentable {
    let onCode: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onCode: onCode)
    }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.ean13, .ean8, .upce])],
            qualityLevel: .balanced,
            recognizesMultipleItems: false,
            isHighlightingEnabled: true
        )
        scanner.delegate = context.coordinator
        return scanner
    }

    func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {
        if !scanner.isScanning {
            try? scanner.startScanning()
        }
    }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let onCode: (String) -> Void
        private var handled = false

        init(onCode: @escaping (String) -> Void) {
            self.onCode = onCode
        }

        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            guard !handled else { return }
            for item in addedItems {
                if case .barcode(let barcode) = item, let value = barcode.payloadStringValue {
                    handled = true
                    dataScanner.stopScanning()
                    onCode(value)
                    return
                }
            }
        }
    }
}
