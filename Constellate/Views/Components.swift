import SwiftUI
import ConstellateCore

/// A book cover: the real one when there is a URL, otherwise a warm cloth-bound placeholder.
struct BookCoverView: View {
    let title: String
    let hue: Double
    var url: URL? = nil
    var customData: Data? = nil

    init(book: Book) {
        self.title = book.title
        self.hue = book.coverHue
        self.url = book.coverURL
        self.customData = book.customCoverData
    }

    init(title: String, hue: Double, url: URL?) {
        self.title = title
        self.hue = hue
        self.url = url
    }

    private var shape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(topLeadingRadius: 3, bottomLeadingRadius: 3, bottomTrailingRadius: 8, topTrailingRadius: 8)
    }

    var body: some View {
        Color.clear
            .aspectRatio(2.0 / 3.0, contentMode: .fit)
            .overlay {
                ZStack(alignment: .topLeading) {
                    LinearGradient(
                        colors: [
                            Color(hue: hue, saturation: 0.50, brightness: 0.50),
                            Color(hue: hue, saturation: 0.60, brightness: 0.34)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    GeometryReader { geo in
                        Text(title)
                            .font(.system(size: max(9, geo.size.width * 0.14), weight: .semibold, design: .serif))
                            .foregroundStyle(Theme.starlight)
                            .padding(geo.size.width * 0.1)
                    }
                    if let customData, let image = UIImage(data: customData) {
                        Image(uiImage: image).resizable().scaledToFill()
                    } else if let url {
                        AsyncImage(url: url) { phase in
                            if let image = phase.image {
                                image.resizable().scaledToFill()
                            }
                        }
                    }
                }
            }
            .clipShape(shape)
            .overlay(alignment: .leading) {
                Rectangle().fill(.black.opacity(0.12)).frame(width: 3)
            }
            .shadow(color: Theme.ink.opacity(0.22), radius: 4, x: 0, y: 3)
            .accessibilityHidden(true)
    }
}

/// A glass tag chip, tinted by its facet.
struct TagChip: View {
    enum Mode {
        case plain
        case include
        case exclude
    }

    let tag: TagRef
    var mode: Mode = .plain

    var body: some View {
        let colors = Theme.colors(for: tag.facet)
        HStack(spacing: 4) {
            switch mode {
            case .plain:
                EmptyView()
            case .include:
                Image(systemName: "plus").font(.caption2.weight(.bold))
            case .exclude:
                Image(systemName: "minus").font(.caption2.weight(.bold))
            }
            Text(tag.name)
                .strikethrough(mode == .exclude)
        }
        .font(.subheadline)
        .foregroundStyle(colors.text)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .glassEffect(.regular.tint(colors.tint.opacity(mode == .exclude ? 0.25 : 0.6)), in: .capsule)
    }
}

/// Stars from 0 to 5, with halves. Tappable when `onSelect` is set.
struct StarRating: View {
    let rating: Double?
    var size: CGFloat = 14
    var onSelect: ((Double) -> Void)? = nil

    var body: some View {
        HStack(spacing: 3) {
            ForEach(1...5, id: \.self) { star in
                if let onSelect {
                    Button {
                        onSelect(Double(star))
                    } label: {
                        Image(systemName: symbol(for: star)).font(.system(size: size))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(star) star\(star == 1 ? "" : "s")")
                } else {
                    Image(systemName: symbol(for: star)).font(.system(size: size))
                }
            }
        }
        .foregroundStyle(Theme.accent)
        .accessibilityElement(children: onSelect == nil ? .ignore : .contain)
        .accessibilityLabel(rating.map { "Rated \($0.formatted()) out of 5" } ?? "Not rated")
    }

    private func symbol(for star: Int) -> String {
        guard let rating else { return "star" }
        if rating >= Double(star) { return "star.fill" }
        if rating >= Double(star) - 0.5 { return "star.leadinghalf.filled" }
        return "star"
    }
}

/// Lays chips out in rows, wrapping to the next row when one is full.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var widest: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > maxWidth {
                y += rowHeight + spacing
                x = 0
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: proposal.width ?? widest, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > bounds.width {
                y += rowHeight + spacing
                x = 0
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: bounds.minX + x, y: bounds.minY + y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

/// A book from the library paired with how it connects to another.
struct LinkedBook: Identifiable {
    let book: Book
    let connection: Connection
    var id: String { connection.id }
}

/// A row linking to another book, with the match and the shared tags that explain it.
struct ConnectionRow: View {
    let book: Book
    let connection: Connection
    var showAuthor = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            BookCoverView(book: book).frame(width: 40)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline) {
                    Text(book.title)
                        .font(.headline)
                        .foregroundStyle(Theme.ink)
                        .lineLimit(2)
                    Spacer(minLength: 8)
                    Text("\(connection.matchPercent)%")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                }
                if showAuthor {
                    Text(book.authorLine).font(.subheadline).foregroundStyle(Theme.muted)
                }
                Text(connection.shared.prefix(4).map(\.name).joined(separator: " · "))
                    .font(.footnote)
                    .foregroundStyle(Theme.muted)
                    .lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(cornerRadius: 18)
        .contentShape(Rectangle())
    }
}

/// A book from Open Library, with a menu to add it to a shelf.
struct OnlineResultRow: View {
    let doc: OpenLibraryDoc
    let inLibrary: Bool
    let onAdd: (ReadingStatus) -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            BookCoverView(title: doc.title, hue: Book.hue(for: doc.title), url: doc.coverURL).frame(width: 44)
            VStack(alignment: .leading, spacing: 4) {
                Text(doc.title).font(.headline).foregroundStyle(Theme.ink).lineLimit(2)
                Text(byline).font(.subheadline).foregroundStyle(Theme.muted).lineLimit(1)
                let tags = doc.suggestedTags(limit: 3)
                if !tags.isEmpty {
                    Text(tags.map(\.name).joined(separator: " · "))
                        .font(.footnote)
                        .foregroundStyle(Theme.muted)
                }
            }
            Spacer(minLength: 4)
            if inLibrary {
                Image(systemName: "checkmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(Theme.accent)
                    .accessibilityLabel("In your library")
            } else {
                Menu {
                    ForEach(ReadingStatus.allCases) { status in
                        Button(status.displayName) { onAdd(status) }
                    }
                } label: {
                    Image(systemName: "plus")
                        .font(.body.weight(.semibold))
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.glass)
                .accessibilityLabel("Add \(doc.title)")
            }
        }
        .glassCard(cornerRadius: 18)
    }

    private var byline: String {
        let author = doc.authorName?.first ?? "Unknown author"
        if let year = doc.firstPublishYear { return "\(author) · \(year)" }
        return author
    }
}
