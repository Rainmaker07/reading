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
    @State private var sky: SkyData?

    /// Changes when the library or lens does, so the map is rebuilt only then (not on every tap).
    private var refreshKey: String {
        "\(lens.rawValue)|\(books.count)|\(books.reduce(0) { $0 &+ $1.tags.count })"
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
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
                } else if let sky {
                    if sky.stars.count < 2 {
                        Text("Not enough tagged books yet. Tap ✦ on the Library tab to fill in tags, then come back.")
                            .foregroundStyle(Theme.muted)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .glassCard()
                    } else {
                        SkyMap(data: sky, selectedID: $selectedID)
                        footer(sky)
                    }
                } else {
                    ProgressView("Placing your books…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }

                if let id = selectedID, let book = books.first(where: { $0.fingerprintID == id }) {
                    selectedCard(book)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 8)
            .background { WarmBackground() }
            .navigationTitle("Taste map")
            .navigationBarTitleDisplayMode(.large)
            .navigationDestination(for: Book.self) { book in
                BookDetailView(book: book)
            }
            .task(id: refreshKey) { await rebuild() }
        }
    }

    private func rebuild() async {
        let inputs = books.map {
            StarInput(
                id: $0.fingerprintID, title: $0.title, wantToRead: $0.status == .wantToRead,
                rating: $0.rating, tags: $0.tagRefs
            )
        }
        let facets = lens.facets
        // The layout is real work, so it runs off the main thread and the app stays responsive.
        let result = await Task.detached(priority: .userInitiated) {
            SkyBuilder.build(inputs, facets: facets)
        }.value
        guard !Task.isCancelled else { return }
        sky = result
        if let id = selectedID, !result.stars.contains(where: { $0.id == id }) { selectedID = nil }
    }

    private func footer(_ sky: SkyData) -> some View {
        HStack(spacing: 14) {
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
            Text(sky.skipped > 0 ? "\(sky.stars.count) shown · \(sky.skipped) untagged" : "\(sky.stars.count) books")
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
                        .lineLimit(1)
                    Text(book.tagRefs.filter { $0.facet == .mood || $0.facet == .trope }.sorted().prefix(3).map(\.name).joined(separator: " · "))
                        .font(.footnote)
                        .foregroundStyle(Theme.muted)
                        .lineLimit(1)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(Theme.muted)
            }
            .glassCard(cornerRadius: 18)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Data, built off the main thread

struct StarInput: Sendable {
    let id: String
    let title: String
    let wantToRead: Bool
    let rating: Double?
    let tags: Set<TagRef>
}

struct SkyData: Sendable {
    struct Star: Sendable {
        let id: String
        let title: String
        let x: Double
        let y: Double
        let wantToRead: Bool
        let rating: Double
        let degree: Int
    }

    struct Region: Sendable {
        let title: String
        let x: Double
        let y: Double
    }

    let stars: [Star]
    let edges: [GraphEdge]
    let regions: [Region]
    /// Star indices, most worth a title first.
    let labelOrder: [Int]
    /// Books left off because they have no tags for this lens.
    let skipped: Int
}

enum SkyBuilder {
    static let worldWidth = 1000.0
    static let worldHeight = 1300.0

    static func build(_ inputs: [StarInput], facets: Set<Facet>) -> SkyData {
        // A book with no tags in this lens has nothing to place it by, so it stays off the map.
        let usable = inputs.compactMap { input -> StarInput? in
            let kept = input.tags.filter { facets.contains($0.facet) }
            guard !kept.isEmpty else { return nil }
            return StarInput(id: input.id, title: input.title, wantToRead: input.wantToRead, rating: input.rating, tags: kept)
        }
        let skipped = inputs.count - usable.count
        guard usable.count >= 2 else {
            return SkyData(stars: [], edges: [], regions: [], labelOrder: [], skipped: skipped)
        }

        let engine = SimilarityEngine(books: usable.map { BookFingerprint(id: $0.id, tags: $0.tags) }, facets: facets)
        let map = TasteMap(engine: engine)

        let world = map.nodes.map {
            LayoutPoint(x: $0.position.x * worldWidth, y: $0.position.y * worldHeight)
        }
        // Only stops stars landing exactly on top of each other; zooming in does the rest.
        let spread = ForceLayout.declutter(
            world, minDX: 22, minDY: 22,
            minX: 20, maxX: worldWidth - 20, minY: 20, maxY: worldHeight - 20, passes: 40
        )

        var degree = Array(repeating: 0, count: usable.count)
        for edge in map.edges where edge.a < degree.count && edge.b < degree.count {
            degree[edge.a] += 1
            degree[edge.b] += 1
        }

        let stars = usable.enumerated().map { index, input in
            SkyData.Star(
                id: input.id, title: input.title, x: spread[index].x, y: spread[index].y,
                wantToRead: input.wantToRead, rating: input.rating ?? 3, degree: degree[index]
            )
        }
        let order = stars.indices.sorted { a, b in
            let pa = stars[a].rating * 2 + Double(stars[a].degree)
            let pb = stars[b].rating * 2 + Double(stars[b].degree)
            return pa == pb ? a < b : pa > pb
        }

        let regions = Regions.labels(
            positions: map.nodes.map(\.position),
            tags: engine.books.map(\.tags),
            weight: { engine.weight(of: $0) }
        ).map {
            SkyData.Region(title: $0.title, x: $0.position.x * worldWidth, y: $0.position.y * worldHeight)
        }

        return SkyData(stars: stars, edges: map.edges, regions: regions, labelOrder: order, skipped: skipped)
    }
}

// MARK: - The sky: one Canvas you can pinch and drag

private struct SkyMap: View {
    let data: SkyData
    @Binding var selectedID: String?

    @State private var zoom: CGFloat = 1
    @State private var pan: CGSize = .zero
    @GestureState private var pinch: CGFloat = 1
    @GestureState private var drag: CGSize = .zero

    private let maxZoom: CGFloat = 12

    private struct Frame {
        let scale: CGFloat
        let centerX: CGFloat
        let centerY: CGFloat

        func point(_ x: Double, _ y: Double) -> CGPoint {
            CGPoint(
                x: centerX + (CGFloat(x) - CGFloat(SkyBuilder.worldWidth) / 2) * scale,
                y: centerY + (CGFloat(y) - CGFloat(SkyBuilder.worldHeight) / 2) * scale
            )
        }
    }

    private var liveZoom: CGFloat { min(max(zoom * pinch, 1), maxZoom) }

    private func makeFrame(in size: CGSize) -> Frame {
        let fit = min(size.width / SkyBuilder.worldWidth, size.height / SkyBuilder.worldHeight)
        let ratio = liveZoom / zoom
        return Frame(
            scale: fit * liveZoom,
            centerX: size.width / 2 + pan.width * ratio + drag.width,
            centerY: size.height / 2 + pan.height * ratio + drag.height
        )
    }

    private func clamped(_ pan: CGSize, zoom: CGFloat, in size: CGSize) -> CGSize {
        let limitX = size.width * (zoom - 1) / 2 + 60
        let limitY = size.height * (zoom - 1) / 2 + 60
        return CGSize(width: min(max(pan.width, -limitX), limitX), height: min(max(pan.height, -limitY), limitY))
    }

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            ZStack(alignment: .topTrailing) {
                RoundedRectangle(cornerRadius: 26)
                    .fill(RadialGradient(colors: [Theme.night, Theme.nightDeep], center: .center, startRadius: 20, endRadius: 420))

                Canvas { context, canvasSize in
                    draw(into: &context, size: canvasSize)
                }
                .clipShape(RoundedRectangle(cornerRadius: 26))
                .gesture(
                    DragGesture(minimumDistance: 4)
                        .updating($drag) { value, state, _ in state = value.translation }
                        .onEnded { value in
                            let moved = CGSize(width: pan.width + value.translation.width, height: pan.height + value.translation.height)
                            pan = clamped(moved, zoom: zoom, in: size)
                        }
                        .simultaneously(with:
                            MagnifyGesture()
                                .updating($pinch) { value, state, _ in state = value.magnification }
                                .onEnded { value in
                                    let next = min(max(zoom * value.magnification, 1), maxZoom)
                                    pan = clamped(CGSize(width: pan.width * next / zoom, height: pan.height * next / zoom), zoom: next, in: size)
                                    zoom = next
                                }
                        )
                )
                .simultaneousGesture(
                    SpatialTapGesture().onEnded { value in select(near: value.location, in: size) }
                )

                if zoom > 1.05 || pan != .zero {
                    Button {
                        withAnimation(.snappy) {
                            zoom = 1
                            pan = .zero
                        }
                    } label: {
                        Image(systemName: "arrow.up.left.and.down.right.magnifyingglass")
                    }
                    .buttonStyle(.glass)
                    .padding(12)
                    .accessibilityLabel("Reset the map view")
                } else {
                    Text("Pinch to zoom · tap a star")
                        .font(.caption2)
                        .foregroundStyle(Theme.starlight.opacity(0.55))
                        .padding(14)
                        .allowsHitTesting(false)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Map of \(data.stars.count) books. Pinch to zoom, tap a star to select it.")
    }

    private func select(near location: CGPoint, in size: CGSize) {
        let frame = makeFrame(in: size)
        var best: (index: Int, distance: CGFloat)?
        for (index, star) in data.stars.enumerated() {
            let p = frame.point(star.x, star.y)
            let d = hypot(p.x - location.x, p.y - location.y)
            if d < 26, d < (best?.distance ?? .infinity) { best = (index, d) }
        }
        selectedID = best.map { data.stars[$0.index].id }
    }

    private func draw(into context: inout GraphicsContext, size: CGSize) {
        let frame = makeFrame(in: size)
        let z = liveZoom
        let visible = CGRect(origin: .zero, size: size).insetBy(dx: -40, dy: -40)
        let points = data.stars.map { frame.point($0.x, $0.y) }

        // Links: two paths in total, so thousands of lines still draw quickly.
        var solid = Path()
        var dashed = Path()
        for edge in data.edges where edge.a < points.count && edge.b < points.count {
            let a = points[edge.a], b = points[edge.b]
            guard visible.contains(a) || visible.contains(b) else { continue }
            let unread = data.stars[edge.a].wantToRead || data.stars[edge.b].wantToRead
            if unread {
                dashed.move(to: a); dashed.addLine(to: b)
            } else {
                solid.move(to: a); solid.addLine(to: b)
            }
        }
        context.stroke(solid, with: .color(Theme.starlight.opacity(0.14)), lineWidth: 0.8)
        context.stroke(dashed, with: .color(Theme.gold.opacity(0.22)), style: StrokeStyle(lineWidth: 0.8, dash: [3, 3]))

        // Stars: flat circles, no blur, so panning stays smooth with hundreds of books.
        let grow = 0.75 + 0.25 * z.squareRoot()
        for (index, star) in data.stars.enumerated() {
            let p = points[index]
            guard visible.contains(p) else { continue }
            let r = (2.4 + CGFloat(star.rating) * 0.55) * grow
            if star.wantToRead {
                context.stroke(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)),
                               with: .color(Theme.gold), lineWidth: 1.3)
            } else {
                let halo = r * 2.4
                context.fill(Path(ellipseIn: CGRect(x: p.x - halo, y: p.y - halo, width: halo * 2, height: halo * 2)),
                             with: .color(Theme.gold.opacity(0.13)))
                context.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)),
                             with: .color(Theme.starlight))
            }
        }

        if let id = selectedID, let index = data.stars.firstIndex(where: { $0.id == id }) {
            let p = points[index]
            context.stroke(Path(ellipseIn: CGRect(x: p.x - 11, y: p.y - 11, width: 22, height: 22)),
                           with: .color(Theme.gold), lineWidth: 1.6)
        }

        // Titles are drawn only where there is room: most important first, skipping any that would overlap.
        var taken: [CGRect] = []
        func fits(_ rect: CGRect) -> Bool {
            guard CGRect(origin: .zero, size: size).insetBy(dx: 4, dy: 4).contains(rect) else { return false }
            return !taken.contains { $0.intersects(rect) }
        }

        // Region names come first while zoomed out, and fade as the books' own titles take over.
        if z < 3.2 {
            let opacity = min(1, (3.2 - z) / 1.2)
            for region in data.regions {
                let p = frame.point(region.x, region.y)
                let width = CGFloat(region.title.count) * 8.4 + 12
                let rect = CGRect(x: p.x - width / 2, y: p.y - 9, width: width, height: 18)
                guard fits(rect) else { continue }
                taken.append(rect)
                context.draw(
                    Text(region.title.uppercased()).font(.system(size: 11, weight: .bold)).tracking(1.4).foregroundColor(Theme.gold.opacity(0.9 * opacity)),
                    at: p, anchor: .center
                )
            }
        }

        func title(_ star: SkyData.Star) -> String {
            let text = star.title.hasPrefix("The ") ? String(star.title.dropFirst(4)) : star.title
            return text.count > 24 ? String(text.prefix(23)) + "…" : text
        }
        func place(_ index: Int, bold: Bool) {
            let p = points[index]
            let text = title(data.stars[index])
            let width = CGFloat(text.count) * 5.9 + 8
            let rect = CGRect(x: p.x - width / 2, y: p.y + 7, width: width, height: 15)
            guard fits(rect) else { return }
            taken.append(rect)
            context.draw(
                Text(text).font(.system(size: 11, weight: bold ? .semibold : .regular))
                    .foregroundColor(data.stars[index].wantToRead ? Theme.gold : Theme.starlight.opacity(bold ? 1 : 0.88)),
                at: CGPoint(x: p.x, y: p.y + 8), anchor: .top
            )
        }

        if let id = selectedID, let index = data.stars.firstIndex(where: { $0.id == id }) {
            place(index, bold: true)
        }
        if z >= 1.7 {
            var placed = 0
            for index in data.labelOrder where visible.contains(points[index]) {
                place(index, bold: false)
                placed += 1
                if placed >= 90 { break }
            }
        }
    }
}
