import Foundation

/// The kinds of tag a book can carry. Each facet is shown as its own row on a book page.
public enum Facet: String, CaseIterable, Codable, Sendable, Identifiable {
    case genre
    case form
    case trope
    case theme
    case mood
    case pace
    case style
    case setting
    case contentWarning
    case custom

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .genre: return "Genre"
        case .form: return "Form"
        case .trope: return "Tropes"
        case .theme: return "Themes"
        case .mood: return "Mood"
        case .pace: return "Pace"
        case .style: return "Style"
        case .setting: return "Setting"
        case .contentWarning: return "Content warnings"
        case .custom: return "Your tags"
        }
    }

    /// How much a shared tag of this facet says about two books being alike.
    public var weight: Double {
        switch self {
        case .genre: return 0.6
        case .form: return 0.3
        case .trope: return 1.3
        case .theme: return 1.0
        case .mood: return 1.0
        case .pace: return 0.6
        case .style: return 1.0
        case .setting: return 0.8
        case .contentWarning: return 0.2
        case .custom: return 0.8
        }
    }

    /// Style facets describe how a book reads; the rest describe what it is about.
    public var isStyle: Bool {
        self == .mood || self == .pace || self == .style
    }

    /// The facets shown on every book page, even when empty.
    public static let primary: [Facet] = [.genre, .trope, .mood, .pace, .style, .setting]

    var sortIndex: Int { Facet.allCases.firstIndex(of: self) ?? 0 }
}

/// A tag: a name inside a facet, such as Mood › Dreamy.
public struct TagRef: Hashable, Codable, Sendable, Comparable {
    public let facet: Facet
    public let name: String

    public init(_ facet: Facet, _ name: String) {
        self.facet = facet
        self.name = name
    }

    /// A stable string form, `facet|name`, used for storage.
    public var key: String { "\(facet.rawValue)|\(name)" }

    public init?(key: String) {
        guard let bar = key.firstIndex(of: "|") else { return nil }
        guard let facet = Facet(rawValue: String(key[..<bar])) else { return nil }
        let name = String(key[key.index(after: bar)...])
        guard !name.isEmpty else { return nil }
        self.init(facet, name)
    }

    public static func < (lhs: TagRef, rhs: TagRef) -> Bool {
        if lhs.facet != rhs.facet { return lhs.facet.sortIndex < rhs.facet.sortIndex }
        return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
    }
}

/// The controlled list of tags, with aliases so "enemies-to-lovers", "Enemies to Lovers"
/// and "e2l" all become one tag.
public struct TagVocabulary: Sendable {
    public let tagsByFacet: [Facet: [String]]
    private let lookup: [String: TagRef]

    public init(tagsByFacet: [Facet: [String]], aliases: [String: TagRef] = [:]) {
        self.tagsByFacet = tagsByFacet
        var lookup: [String: TagRef] = [:]
        for facet in Facet.allCases {
            for name in tagsByFacet[facet] ?? [] {
                let folded = TagVocabulary.fold(name)
                if lookup[folded] == nil {
                    lookup[folded] = TagRef(facet, name)
                }
            }
        }
        for (alias, ref) in aliases {
            lookup[TagVocabulary.fold(alias)] = ref
        }
        self.lookup = lookup
    }

    public func tags(in facet: Facet) -> [TagRef] {
        (tagsByFacet[facet] ?? []).map { TagRef(facet, $0) }
    }

    public var allTags: [TagRef] {
        Facet.allCases.flatMap { tags(in: $0) }
    }

    /// Lowercases and drops everything but letters and digits.
    public static func fold(_ text: String) -> String {
        var out = ""
        for scalar in text.lowercased().unicodeScalars where CharacterSet.alphanumerics.contains(scalar) {
            out.unicodeScalars.append(scalar)
        }
        return out
    }

    /// Finds the vocabulary tag for some free text, or nil when it is not a known tag.
    /// A facet hint wins when the same name exists in several facets.
    public func normalize(_ raw: String, preferring facet: Facet? = nil) -> TagRef? {
        let folded = TagVocabulary.fold(raw)
        guard !folded.isEmpty else { return nil }
        if let facet {
            if let name = (tagsByFacet[facet] ?? []).first(where: { TagVocabulary.fold($0) == folded }) {
                return TagRef(facet, name)
            }
        }
        return lookup[folded]
    }

    /// Like `normalize`, but makes a new tag in the hinted facet (or "Your tags") when unknown.
    public func normalizeOrCustom(_ raw: String, preferring facet: Facet? = nil) -> TagRef? {
        if let known = normalize(raw, preferring: facet) { return known }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let name = trimmed.prefix(1).uppercased() + trimmed.dropFirst()
        return TagRef(facet ?? .custom, name)
    }
}

extension TagVocabulary {
    /// The built-in vocabulary. Mood and pace follow the StoryGraph terms so imports line up.
    public static let standard = TagVocabulary(
        tagsByFacet: [
            .genre: [
                "Fantasy", "Science fiction", "Literary fiction", "Historical fiction", "Mystery",
                "Thriller", "Horror", "Romance", "Romantasy", "Contemporary", "Magical realism",
                "Dystopian", "Cozy fantasy", "Cozy mystery", "Young adult", "Middle grade",
                "Nonfiction", "Memoir", "Biography", "Essays", "Poetry", "Classics", "Humor",
                "Adventure"
            ],
            .form: [
                "Novel", "Novella", "Short stories", "Graphic novel", "Audiobook", "Poetry collection",
                "Series"
            ],
            .trope: [
                "Found family", "Enemies to lovers", "Rivals to lovers", "Friends to lovers", "Slow burn",
                "Second chance", "Chosen one", "Heist", "Quest", "Magic school", "Unreliable narrator",
                "Morally grey lead", "Redemption arc", "Coming of age", "Locked room", "Time loop",
                "Portal fantasy", "Retelling", "Fake dating", "Forced proximity", "Grumpy and sunshine",
                "Mentor and student", "Magical contest", "Small town", "Secret society",
                "Stories within stories", "Snarky narrator", "Ensemble cast", "Robot companion",
                "Unlikely friendship"
            ],
            .theme: [
                "Grief", "Identity", "Belonging", "Power", "Love", "Family", "Memory", "Hope", "Survival",
                "Colonialism", "Faith", "Ambition", "Nature", "Friendship"
            ],
            .mood: [
                "Adventurous", "Challenging", "Dark", "Emotional", "Funny", "Hopeful", "Informative",
                "Inspiring", "Lighthearted", "Mysterious", "Reflective", "Relaxing", "Sad", "Tense",
                "Cozy", "Dreamy", "Bittersweet", "Atmospheric", "Romantic", "Whimsical"
            ],
            .pace: ["Slow", "Medium", "Fast"],
            .style: [
                "Lyrical prose", "Spare prose", "Witty", "Non-linear", "Multiple POV", "First person",
                "Epistolary", "Character-driven", "Plot-driven", "Dialogue-heavy", "Descriptive",
                "Experimental", "Short chapters", "Dense"
            ],
            .setting: [
                "Victorian era", "Regency era", "Medieval", "Ancient world", "Contemporary city",
                "Small town", "Space", "Space station", "Academia", "Sea", "Forest", "Circus", "Library",
                "Labyrinth", "Desert", "Alternate history", "Secondary world", "Near future"
            ],
            .contentWarning: [
                "Death", "Violence", "Grief", "Abuse", "Suicide", "Self-harm", "War", "Sexual content",
                "Animal death", "Addiction"
            ],
            .custom: []
        ],
        aliases: [
            "e2l": TagRef(.trope, "Enemies to lovers"),
            "sci-fi": TagRef(.genre, "Science fiction"),
            "scifi": TagRef(.genre, "Science fiction"),
            "sf": TagRef(.genre, "Science fiction"),
            "ya": TagRef(.genre, "Young adult"),
            "historical": TagRef(.genre, "Historical fiction"),
            "fantasy fiction": TagRef(.genre, "Fantasy"),
            "fiction, fantasy, general": TagRef(.genre, "Fantasy"),
            "fiction, science fiction, general": TagRef(.genre, "Science fiction"),
            "detective and mystery stories": TagRef(.genre, "Mystery"),
            "love stories": TagRef(.genre, "Romance"),
            "horror tales": TagRef(.genre, "Horror"),
            "slow-paced": TagRef(.pace, "Slow"),
            "medium-paced": TagRef(.pace, "Medium"),
            "fast-paced": TagRef(.pace, "Fast"),
            "graphic novels": TagRef(.form, "Graphic novel"),
            "comics": TagRef(.form, "Graphic novel"),
            "short story": TagRef(.form, "Short stories"),
            "audio": TagRef(.form, "Audiobook"),
            "found-family": TagRef(.trope, "Found family"),
            "space opera": TagRef(.setting, "Space"),
            "outer space": TagRef(.setting, "Space"),
            "circus": TagRef(.setting, "Circus"),
            "magic": TagRef(.genre, "Fantasy")
        ]
    )
}
