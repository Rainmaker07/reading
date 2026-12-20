import Foundation

/// A point in the unit square (0...1 on both axes).
public struct LayoutPoint: Sendable, Hashable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

public struct GraphEdge: Sendable, Hashable {
    public let a: Int
    public let b: Int
    public let weight: Double

    public init(a: Int, b: Int, weight: Double) {
        self.a = a
        self.b = b
        self.weight = weight
    }
}

/// A simple, deterministic force-directed layout: linked books pull together, all books push apart.
public enum ForceLayout {
    public static func layout(nodeCount: Int, edges: [GraphEdge], iterations: Int = 300) -> [LayoutPoint] {
        guard nodeCount > 0 else { return [] }
        if nodeCount == 1 { return [LayoutPoint(x: 0.5, y: 0.5)] }

        var positions = (0..<nodeCount).map { i -> LayoutPoint in
            let angle = Double(i) / Double(nodeCount) * 2 * Double.pi
            let radius = 0.3 + 0.05 * Double(i % 3)
            return LayoutPoint(x: 0.5 + radius * cos(angle), y: 0.5 + radius * sin(angle))
        }
        let ideal = (1.0 / Double(nodeCount)).squareRoot()
        var temperature = 0.1

        for _ in 0..<iterations {
            var dx = Array(repeating: 0.0, count: nodeCount)
            var dy = Array(repeating: 0.0, count: nodeCount)

            for i in 0..<nodeCount {
                for j in (i + 1)..<nodeCount {
                    let ox = positions[i].x - positions[j].x
                    let oy = positions[i].y - positions[j].y
                    let distance = max((ox * ox + oy * oy).squareRoot(), 0.01)
                    let force = ideal * ideal / distance
                    dx[i] += ox / distance * force
                    dy[i] += oy / distance * force
                    dx[j] -= ox / distance * force
                    dy[j] -= oy / distance * force
                }
            }
            for edge in edges where edge.a != edge.b && edge.a < nodeCount && edge.b < nodeCount {
                let ox = positions[edge.a].x - positions[edge.b].x
                let oy = positions[edge.a].y - positions[edge.b].y
                let distance = max((ox * ox + oy * oy).squareRoot(), 0.01)
                let force = distance * distance / ideal * (0.5 + edge.weight)
                dx[edge.a] -= ox / distance * force
                dy[edge.a] -= oy / distance * force
                dx[edge.b] += ox / distance * force
                dy[edge.b] += oy / distance * force
            }
            for i in 0..<nodeCount {
                dx[i] += (0.5 - positions[i].x) * 0.4
                dy[i] += (0.5 - positions[i].y) * 0.4
                let length = max((dx[i] * dx[i] + dy[i] * dy[i]).squareRoot(), 0.0001)
                let step = min(length, temperature)
                // No clamping here: pinning books to the walls collapsed clusters into lines.
                positions[i].x += dx[i] / length * step
                positions[i].y += dy[i] / length * step
            }
            temperature = max(temperature * 0.98, 0.002)
        }
        return fit(positions, margin: 0.1)
    }

    /// Nudges points apart until no two are closer than `minDX` across and `minDY` down at once,
    /// so a star and its title never sit on top of another. Works in any units (the app uses pixels).
    /// Points stay inside the given bounds. Identical points separate by index, so the result is stable.
    public static func declutter(
        _ points: [LayoutPoint],
        minDX: Double, minDY: Double,
        minX: Double, maxX: Double, minY: Double, maxY: Double,
        passes: Int = 80
    ) -> [LayoutPoint] {
        var p = points
        guard p.count > 1 else { return p }
        for _ in 0..<passes {
            var moved = false
            for i in 0..<p.count {
                for j in (i + 1)..<p.count {
                    let dx = p[j].x - p[i].x
                    let dy = p[j].y - p[i].y
                    let overlapX = minDX - abs(dx)
                    let overlapY = minDY - abs(dy)
                    guard overlapX > 0, overlapY > 0 else { continue }
                    moved = true
                    if overlapY / minDY <= overlapX / minDX {
                        let push = overlapY / 2 + 0.5
                        let sign = dy >= 0 ? 1.0 : -1.0
                        p[i].y -= sign * push
                        p[j].y += sign * push
                    } else {
                        let push = overlapX / 2 + 0.5
                        let sign = dx >= 0 ? 1.0 : -1.0
                        p[i].x -= sign * push
                        p[j].x += sign * push
                    }
                }
            }
            for i in p.indices {
                p[i].x = min(max(p[i].x, minX), maxX)
                p[i].y = min(max(p[i].y, minY), maxY)
            }
            if !moved { break }
        }
        return p
    }

    /// Scales the points to fill the square, keeping a margin. Proportions are kept, except that a
    /// wide or tall layout may be stretched by up to `maxStretch` so it fills a portrait screen.
    static func fit(_ points: [LayoutPoint], margin: Double, maxStretch: Double = 1.8) -> [LayoutPoint] {
        guard let minX = points.map(\.x).min(), let maxX = points.map(\.x).max(),
              let minY = points.map(\.y).min(), let maxY = points.map(\.y).max() else { return points }
        let width = maxX - minX
        let height = maxY - minY
        guard max(width, height) > 0.0001 else { return points.map { _ in LayoutPoint(x: 0.5, y: 0.5) } }
        let span = 1 - 2 * margin
        var scaleX = span / max(width, 0.0001)
        var scaleY = span / max(height, 0.0001)
        if scaleY > scaleX {
            scaleY = min(scaleY, scaleX * maxStretch)
        } else {
            scaleX = min(scaleX, scaleY * maxStretch)
        }
        let offsetX = 0.5 - (minX + width / 2) * scaleX
        let offsetY = 0.5 - (minY + height / 2) * scaleY
        return points.map { point in
            LayoutPoint(x: point.x * scaleX + offsetX, y: point.y * scaleY + offsetY)
        }
    }
}

/// The graph behind the taste map: positioned books, links, and a label per cluster.
public struct TasteMap: Sendable {
    public struct Node: Sendable, Identifiable, Hashable {
        public let id: String
        public let position: LayoutPoint
        public let cluster: Int
    }

    public struct ClusterLabel: Sendable, Identifiable, Hashable {
        public let id: Int
        public let title: String
        public let position: LayoutPoint
        /// Indices into `nodes` of the books in this cluster.
        public let members: [Int]
    }

    public let nodes: [Node]
    public let edges: [GraphEdge]
    public let labels: [ClusterLabel]

    public init(engine: SimilarityEngine, threshold: Double = 0.12, maxLinksPerBook: Int = 3) {
        let books = engine.books
        var indexByID: [String: Int] = [:]
        for (i, book) in books.enumerated() { indexByID[book.id] = i }

        var edgeWeights: [Int: [Int: Double]] = [:]
        for (i, book) in books.enumerated() {
            for connection in engine.connections(for: book.id, limit: maxLinksPerBook, minimumScore: threshold) {
                guard let j = indexByID[connection.id] else { continue }
                let a = min(i, j), b = max(i, j)
                edgeWeights[a, default: [:]][b] = max(edgeWeights[a]?[b] ?? 0, connection.score)
            }
        }
        var edges: [GraphEdge] = []
        for a in edgeWeights.keys.sorted() {
            for b in (edgeWeights[a] ?? [:]).keys.sorted() {
                edges.append(GraphEdge(a: a, b: b, weight: edgeWeights[a]?[b] ?? 0))
            }
        }

        let positions = ForceLayout.layout(nodeCount: books.count, edges: edges)
        let components = TasteMap.components(nodeCount: books.count, edges: edges)
        var clusterOf = Array(repeating: 0, count: books.count)
        for (c, members) in components.enumerated() {
            for m in members { clusterOf[m] = c }
        }

        self.edges = edges
        self.nodes = books.enumerated().map { i, book in
            Node(id: book.id, position: positions[i], cluster: clusterOf[i])
        }

        var labels: [ClusterLabel] = []
        for (c, members) in components.enumerated() where members.count >= 2 {
            var counts: [TagRef: Int] = [:]
            for m in members {
                for tag in books[m].tags { counts[tag, default: 0] += 1 }
            }
            let best = counts
                .filter { $0.value >= 2 }
                .max { lhs, rhs in
                    let l = Double(lhs.value) * engine.weight(of: lhs.key)
                    let r = Double(rhs.value) * engine.weight(of: rhs.key)
                    return l == r ? rhs.key < lhs.key : l < r
                }
            guard let tag = best?.key else { continue }
            let cx = members.reduce(0.0) { $0 + positions[$1].x } / Double(members.count)
            let top = members.map { positions[$0].y }.min() ?? 0.5
            labels.append(ClusterLabel(id: c, title: tag.name, position: LayoutPoint(x: cx, y: max(top - 0.08, 0.03)), members: members))
        }
        self.labels = labels
    }

    /// Groups of books joined by links (union-find).
    public static func components(nodeCount: Int, edges: [GraphEdge]) -> [[Int]] {
        var parent = Array(0..<nodeCount)
        func find(_ x: Int) -> Int {
            var x = x
            while parent[x] != x {
                parent[x] = parent[parent[x]]
                x = parent[x]
            }
            return x
        }
        for edge in edges where edge.a < nodeCount && edge.b < nodeCount {
            let ra = find(edge.a), rb = find(edge.b)
            if ra != rb { parent[max(ra, rb)] = min(ra, rb) }
        }
        var groups: [Int: [Int]] = [:]
        for i in 0..<nodeCount { groups[find(i), default: []].append(i) }
        return groups.keys.sorted().map { groups[$0] ?? [] }
    }
}

/// A name for a region of the map, such as "Dreamy" over the cluster of dreamy books.
public struct RegionLabel: Sendable, Identifiable, Hashable {
    public let id: Int
    public let title: String
    public let position: LayoutPoint
    public let count: Int
}

public enum Regions {
    /// Splits the placed books into a handful of regions (k-means on position) and names each after
    /// the tag its books share most, favouring rarer tags. A tag names at most one region.
    public static func labels(
        positions: [LayoutPoint],
        tags: [Set<TagRef>],
        weight: (TagRef) -> Double,
        maxRegions: Int = 8
    ) -> [RegionLabel] {
        let n = positions.count
        guard n >= 6, tags.count == n else { return [] }
        let k = min(max(n / 6, 2), maxRegions)

        // Farthest-first starting points, so the result never depends on random choices.
        let meanX = positions.map(\.x).reduce(0, +) / Double(n)
        let meanY = positions.map(\.y).reduce(0, +) / Double(n)
        func dist(_ a: LayoutPoint, _ b: LayoutPoint) -> Double {
            (a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y)
        }
        var centers = [positions.min { dist($0, LayoutPoint(x: meanX, y: meanY)) < dist($1, LayoutPoint(x: meanX, y: meanY)) }!]
        while centers.count < k {
            let next = positions.max { a, b in
                centers.map { dist(a, $0) }.min()! < centers.map { dist(b, $0) }.min()!
            }!
            centers.append(next)
        }

        var assignment = Array(repeating: 0, count: n)
        for _ in 0..<12 {
            for i in 0..<n {
                assignment[i] = centers.indices.min { dist(positions[i], centers[$0]) < dist(positions[i], centers[$1]) }!
            }
            for c in centers.indices {
                let members = assignment.indices.filter { assignment[$0] == c }
                guard !members.isEmpty else { continue }
                centers[c] = LayoutPoint(
                    x: members.map { positions[$0].x }.reduce(0, +) / Double(members.count),
                    y: members.map { positions[$0].y }.reduce(0, +) / Double(members.count)
                )
            }
        }

        var groups = centers.indices.map { c in assignment.indices.filter { assignment[$0] == c } }
        groups.sort { $0.count > $1.count }
        var used = Set<TagRef>()
        var labels: [RegionLabel] = []
        for (id, members) in groups.enumerated() where members.count >= 3 {
            var counts: [TagRef: Int] = [:]
            for m in members { for tag in tags[m] { counts[tag, default: 0] += 1 } }
            let need = max(2, Int((Double(members.count) * 0.3).rounded(.up)))
            let best = counts
                .filter { $0.value >= need && !used.contains($0.key) }
                .max { lhs, rhs in
                    let l = Double(lhs.value) * weight(lhs.key)
                    let r = Double(rhs.value) * weight(rhs.key)
                    return l == r ? rhs.key < lhs.key : l < r
                }
            guard let tag = best?.key else { continue }
            used.insert(tag)
            labels.append(RegionLabel(
                id: id, title: tag.name,
                position: LayoutPoint(
                    x: members.map { positions[$0].x }.reduce(0, +) / Double(members.count),
                    y: members.map { positions[$0].y }.reduce(0, +) / Double(members.count)
                ),
                count: members.count
            ))
        }
        return labels
    }
}
