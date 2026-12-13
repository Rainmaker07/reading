import Foundation

/// The tags of one book, as the similarity engine sees it.
public struct BookFingerprint: Sendable, Hashable {
    public let id: String
    public let tags: Set<TagRef>

    public init(id: String, tags: Set<TagRef>) {
        self.id = id
        self.tags = tags
    }
}

/// A link from one book to another, with the shared tags that explain it, strongest first.
public struct Connection: Sendable, Identifiable, Hashable {
    public let id: String
    public let score: Double
    public let shared: [TagRef]

    public init(id: String, score: Double, shared: [TagRef]) {
        self.id = id
        self.score = score
        self.shared = shared
    }

    /// The score as a friendly percentage. Weighted overlap scores run low, so the
    /// square root spreads them over a range that reads naturally.
    public var matchPercent: Int {
        Int((min(max(score, 0), 1).squareRoot() * 100).rounded())
    }
}

/// Scores how alike books are from their tags.
///
/// Rare tags count for more than common ones (like TF-IDF), and each facet has its own weight.
/// `styleBias` moves the balance between content tags (0) and style tags (1); 0.5 treats them equally.
public struct SimilarityEngine: Sendable {
    public let books: [BookFingerprint]
    public let facets: Set<Facet>
    private let index: [String: Int]
    private let idf: [TagRef: Double]

    public init(books: [BookFingerprint], facets: Set<Facet> = Set(Facet.allCases)) {
        let filtered = books.map { book in
            BookFingerprint(id: book.id, tags: book.tags.filter { facets.contains($0.facet) })
        }
        self.books = filtered
        self.facets = facets

        var documentFrequency: [TagRef: Int] = [:]
        for book in filtered {
            for tag in book.tags {
                documentFrequency[tag, default: 0] += 1
            }
        }
        let count = Double(filtered.count)
        var idf: [TagRef: Double] = [:]
        for (tag, frequency) in documentFrequency {
            idf[tag] = log((count + 1) / (Double(frequency) + 1)) + 1
        }
        self.idf = idf

        var index: [String: Int] = [:]
        for (position, book) in filtered.enumerated() {
            index[book.id] = position
        }
        self.index = index
    }

    public func fingerprint(for id: String) -> BookFingerprint? {
        index[id].map { books[$0] }
    }

    public func weight(of tag: TagRef, styleBias: Double = 0.5) -> Double {
        let bias = min(max(styleBias, 0), 1)
        let mix = tag.facet.isStyle ? bias : 1 - bias
        let mixFactor = 0.1 + 1.8 * mix
        return (idf[tag] ?? 1) * tag.facet.weight * mixFactor
    }

    /// Weighted Jaccard overlap of two tag sets, from 0 to 1.
    public func similarity(_ a: Set<TagRef>, _ b: Set<TagRef>, styleBias: Double = 0.5) -> (score: Double, shared: [TagRef]) {
        let union = a.union(b)
        guard !union.isEmpty else { return (0, []) }
        let total = union.reduce(0.0) { $0 + weight(of: $1, styleBias: styleBias) }
        guard total > 0 else { return (0, []) }
        let shared = strongestFirst(a.intersection(b), styleBias: styleBias)
        let sharedWeight = shared.reduce(0.0) { $0 + weight(of: $1, styleBias: styleBias) }
        return (sharedWeight / total, shared)
    }

    /// The books most like the given one.
    public func connections(for id: String, limit: Int = 5, styleBias: Double = 0.5, minimumScore: Double = 0.04) -> [Connection] {
        guard let me = fingerprint(for: id) else { return [] }
        let all = books.compactMap { other -> Connection? in
            guard other.id != id else { return nil }
            let result = similarity(me.tags, other.tags, styleBias: styleBias)
            guard result.score >= minimumScore, !result.shared.isEmpty else { return nil }
            return Connection(id: other.id, score: result.score, shared: result.shared)
        }
        return Array(sorted(all).prefix(limit))
    }

    /// Ranks books for Discover: by how many wanted tags they carry and, with a seed,
    /// by how alike they are to it. Books with an unwanted tag are left out.
    public func rank(
        include: Set<TagRef>,
        exclude: Set<TagRef>,
        seedID: String?,
        candidates: [String]? = nil,
        styleBias: Double = 0.5
    ) -> [Connection] {
        let pool = candidates.map { Set($0) }
        let seed = seedID.flatMap { fingerprint(for: $0) }
        let includeWeight = include.reduce(0.0) { $0 + weight(of: $1, styleBias: styleBias) }
        var results: [Connection] = []

        for book in books {
            if let pool, !pool.contains(book.id) { continue }
            if book.id == seedID { continue }
            if !book.tags.isDisjoint(with: exclude) { continue }

            var parts: [Double] = []
            var reasons: [TagRef] = []
            if !include.isEmpty {
                let matched = strongestFirst(include.intersection(book.tags), styleBias: styleBias)
                let matchedWeight = matched.reduce(0.0) { $0 + weight(of: $1, styleBias: styleBias) }
                parts.append(includeWeight > 0 ? matchedWeight / includeWeight : 0)
                reasons.append(contentsOf: matched)
            }
            if let seed {
                let result = similarity(seed.tags, book.tags, styleBias: styleBias)
                parts.append(result.score)
                reasons.append(contentsOf: result.shared.filter { !reasons.contains($0) })
            }
            guard !parts.isEmpty else { continue }
            let score = parts.reduce(0, +) / Double(parts.count)
            if score > 0 {
                results.append(Connection(id: book.id, score: score, shared: reasons))
            }
        }
        return sorted(results)
    }

    private func strongestFirst(_ tags: Set<TagRef>, styleBias: Double) -> [TagRef] {
        tags.sorted { lhs, rhs in
            let l = weight(of: lhs, styleBias: styleBias)
            let r = weight(of: rhs, styleBias: styleBias)
            return l == r ? lhs < rhs : l > r
        }
    }

    private func sorted(_ connections: [Connection]) -> [Connection] {
        connections.sorted { $0.score == $1.score ? $0.id < $1.id : $0.score > $1.score }
    }
}
