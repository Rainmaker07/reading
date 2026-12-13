import SwiftUI
import SwiftData
import ConstellateCore

struct TasteMapView: View {
    enum Lens: String, CaseIterable, Identifiable {
        case everything = "Everything"
        case mood = "Mood"
        case tropes = "Tropes"
        case style = "Style"

        var id: String { rawValue }

        var facets: Set<Facet> {
            switch self {
            case .everything: return Set(Facet.allCases).subtracting([.contentWarning, .form])
            case .mood: return [.mood, .pace]
            case .tropes: return [.trope, .theme]
            case .style: return [.style, .pace]
            }
        }
    }

    @Query private var books: [Book]
    @State private var lens: Lens = .everything
    @State private var selectedID: String?

    private var map: TasteMap {
        TasteMap(engine: LibraryIndex.engine(for: books, facets: lens.facets))
    }

    private var booksByID: [String: Book] {
        Dictionary(books.map { ($0.fingerprintID, $0) }, uniquingKeysWith: { first, _ in first })
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Picker("Lens", selection: $lens) {
                        ForEach(Lens.allCases) { lens in
                            Text(lens.rawValue).tag(lens)
                        }
                    }
                    .pickerStyle(.segmented)

                    if books.count < 2 {
                        Text("Add a few tagged books and your map of stars appears here.")
                            .foregroundStyle(Theme.muted)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .glassCard()
                    } else {
                        sky
                        legend
                        if let id = selectedID, let book = booksByID[id] {
                            selectedCard(book)
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
            .background { WarmBackground() }
            .navigationTitle("Taste map")
            .navigationDestination(for: Book.self) { book in
                BookDetailView(book: book)
            }
        }
    }

    private var sky: some View {
        let current = map
        let lookup = booksByID
        return GeometryReader { geo in
            let size = geo.size
            ZStack {
                RoundedRectangle(cornerRadius: 26)
                    .fill(RadialGradient(colors: [Theme.night, Theme.nightDeep], center: .center, startRadius: 20, endRadius: 360))

                Canvas { context, _ in
                    for edge in current.edges {
                        let a = point(current.nodes[edge.a].position, in: size)
                        let b = point(current.nodes[edge.b].position, in: size)
                        var path = Path()
                        path.move(to: a)
                        path.addLine(to: b)
                        let unread = lookup[current.nodes[edge.a].id]?.status == .wantToRead
                            || lookup[current.nodes[edge.b].id]?.status == .wantToRead
                        context.stroke(
                            path,
                            with: .color((unread ? Theme.gold : Theme.starlight).opacity(0.25 + edge.weight * 0.5)),
                            style: StrokeStyle(lineWidth: 1.2, dash: unread ? [4, 4] : [])
                        )
                    }
                }

                ForEach(current.labels) { label in
                    Text(label.title.uppercased())
                        .font(.caption2.weight(.semibold))
                        .tracking(1.2)
                        .foregroundStyle(Theme.gold.opacity(0.85))
                        .position(point(label.position, in: size))
                        .accessibilityHidden(true)
                }

                ForEach(current.nodes) { node in
                    if let book = lookup[node.id] {
                        Button {
                            selectedID = node.id
                        } label: {
                            StarNode(book: book, isSelected: selectedID == node.id)
                        }
                        .buttonStyle(.plain)
                        .position(point(node.position, in: size))
                        .accessibilityLabel("\(book.title), \(book.status.displayName)")
                    }
                }
            }
        }
        .frame(height: 440)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Map of your books")
    }

    /// Keeps stars and their labels clear of the sky's edges.
    private func point(_ p: LayoutPoint, in size: CGSize) -> CGPoint {
        let insetX: CGFloat = 60
        let insetY: CGFloat = 34
        return CGPoint(
            x: insetX + p.x * max(size.width - 2 * insetX, 1),
            y: insetY + p.y * max(size.height - 2 * insetY, 1)
        )
    }

    private var legend: some View {
        HStack(spacing: 16) {
            Label {
                Text("Read")
            } icon: {
                Circle().fill(Theme.ink).frame(width: 9, height: 9)
            }
            Label {
                Text("Want to read")
            } icon: {
                Circle().strokeBorder(Theme.accent, style: StrokeStyle(lineWidth: 1.5, dash: [2, 2])).frame(width: 11, height: 11)
            }
            Spacer()
        }
        .font(.caption)
        .foregroundStyle(Theme.muted)
    }

    private func selectedCard(_ book: Book) -> some View {
        NavigationLink(value: book) {
            HStack(spacing: 12) {
                BookCoverView(book: book).frame(width: 40)
                VStack(alignment: .leading, spacing: 3) {
                    Text(book.title)
                        .font(.headline)
                        .foregroundStyle(Theme.ink)
                    Text(book.tagRefs.filter { $0.facet == .mood || $0.facet == .trope }.sorted().prefix(3).map(\.name).joined(separator: " · "))
                        .font(.footnote)
                        .foregroundStyle(Theme.muted)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(Theme.muted)
            }
            .glassCard(cornerRadius: 18)
        }
        .buttonStyle(.plain)
    }
}

private struct StarNode: View {
    let book: Book
    let isSelected: Bool

    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                if book.status == .wantToRead {
                    Circle()
                        .strokeBorder(Theme.gold, style: StrokeStyle(lineWidth: 2, dash: [3, 3]))
                        .frame(width: 18, height: 18)
                } else {
                    Circle()
                        .fill(Theme.starlight)
                        .frame(width: diameter, height: diameter)
                        .shadow(color: Theme.gold.opacity(0.8), radius: isSelected ? 10 : 5)
                }
                if isSelected {
                    Circle().stroke(Theme.gold, lineWidth: 1).frame(width: 30, height: 30)
                }
            }
            .frame(width: 32, height: 32)
            Text(shortTitle)
                .font(.caption2)
                .foregroundStyle(book.status == .wantToRead ? Theme.gold : Theme.starlight.opacity(0.9))
                .lineLimit(1)
                .fixedSize()
        }
        .contentShape(Rectangle())
    }

    private var diameter: CGFloat {
        8 + CGFloat(book.rating ?? 3) * 2
    }

    private var shortTitle: String {
        let title = book.title.hasPrefix("The ") ? String(book.title.dropFirst(4)) : book.title
        return title.count > 16 ? String(title.prefix(15)) + "…" : title
    }
}
