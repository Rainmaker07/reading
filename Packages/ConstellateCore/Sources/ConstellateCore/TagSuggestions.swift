import Foundation

/// Where a suggested tag came from.
public enum SuggestionSource: String, Sendable, Hashable, CaseIterable {
    case description
    case subjects
    case model
    case community
    case claude
}

/// A tag the app thinks fits a book, with how sure it is and why.
public struct TagSuggestion: Sendable, Hashable, Identifiable {
    public let tag: TagRef
    public let confidence: Double
    public let reason: String
    public let sources: Set<SuggestionSource>

    public init(tag: TagRef, confidence: Double, reason: String, sources: Set<SuggestionSource>) {
        self.tag = tag
        self.confidence = confidence
        self.reason = reason
        self.sources = sources
    }

    public var id: String { tag.key }
}

/// Finds tags by looking for telltale words and phrases in a book's title and description.
public enum KeywordTagger {
    struct Cue {
        let phrases: [String]
        let tag: TagRef
        let weight: Double
    }

    /// Lowercased words separated by single spaces, with a space at both ends, for whole-word matching.
    static func normalized(_ text: String) -> String {
        var out = ""
        var lastWasSpace = true
        for scalar in text.lowercased().unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) {
                out.unicodeScalars.append(scalar)
                lastWasSpace = false
            } else if !lastWasSpace {
                out.append(" ")
                lastWasSpace = true
            }
        }
        return " " + out + (lastWasSpace ? "" : " ")
    }

    public static func suggestions(in text: String) -> [TagSuggestion] {
        let haystack = normalized(text)
        guard haystack.count > 2 else { return [] }

        var weights: [TagRef: Double] = [:]
        var matches: [TagRef: [String]] = [:]
        var order: [TagRef] = []

        for cue in cues {
            guard let phrase = cue.phrases.first(where: { haystack.contains(" " + normalized($0).trimmingCharacters(in: .whitespaces) + " ") }) else {
                continue
            }
            if weights[cue.tag] == nil { order.append(cue.tag) }
            let shown = normalized(phrase).trimmingCharacters(in: .whitespaces)
            var seen = matches[cue.tag] ?? []
            if !seen.contains(shown) { seen.append(shown) }
            matches[cue.tag] = seen
            weights[cue.tag] = max(weights[cue.tag] ?? 0, cue.weight)
        }

        var results: [TagSuggestion] = []
        for tag in order {
            let found = matches[tag] ?? []
            let confidence = min(0.9, (weights[tag] ?? 0) + 0.1 * Double(max(found.count - 1, 0)))
            let quoted = found.prefix(2).map { "“\($0)”" }.joined(separator: ", ")
            results.append(TagSuggestion(tag: tag, confidence: confidence, reason: "Mentions \(quoted)", sources: [.description]))
        }
        return results.sorted { $0.confidence == $1.confidence ? $0.tag < $1.tag : $0.confidence > $1.confidence }
    }

    static let cues: [Cue] = {
        var list: [Cue] = []
        func add(_ phrases: [String], _ facet: Facet, _ name: String, _ weight: Double) {
            list.append(Cue(phrases: phrases, tag: TagRef(facet, name), weight: weight))
        }

        // Tropes
        add(["found family", "chosen family"], .trope, "Found family", 0.7)
        add(["enemies to lovers", "enemies turned lovers"], .trope, "Enemies to lovers", 0.7)
        add(["rivals to lovers", "rivals turned lovers"], .trope, "Rivals to lovers", 0.7)
        add(["friends to lovers"], .trope, "Friends to lovers", 0.7)
        add(["slow burn"], .trope, "Slow burn", 0.65)
        add(["second chance romance", "second chance at love"], .trope, "Second chance", 0.6)
        add(["chosen one", "prophesied"], .trope, "Chosen one", 0.55)
        add(["heist", "con artist", "con artists"], .trope, "Heist", 0.6)
        add(["quest", "perilous journey"], .trope, "Quest", 0.5)
        add(["magic school", "school of magic", "school for magic", "wizarding school", "school for wizards"], .trope, "Magic school", 0.65)
        add(["unreliable narrator", "unreliable"], .trope, "Unreliable narrator", 0.55)
        add(["morally grey", "morally gray", "antihero", "anti hero"], .trope, "Morally grey lead", 0.6)
        add(["redemption"], .trope, "Redemption arc", 0.5)
        add(["coming of age"], .trope, "Coming of age", 0.65)
        add(["locked room"], .trope, "Locked room", 0.6)
        add(["time loop", "same day over and over", "relive the same day"], .trope, "Time loop", 0.65)
        add(["portal", "doorway to another world", "into another world"], .trope, "Portal fantasy", 0.5)
        add(["retelling", "retold", "reimagining", "reimagines"], .trope, "Retelling", 0.6)
        add(["fake dating", "fake relationship", "pretend to date", "pretending to date", "fake engagement"], .trope, "Fake dating", 0.65)
        add(["forced proximity", "trapped together", "stranded together", "snowed in together"], .trope, "Forced proximity", 0.55)
        add(["grumpy sunshine", "grumpy and sunshine"], .trope, "Grumpy and sunshine", 0.65)
        add(["mentor"], .trope, "Mentor and student", 0.4)
        add(["small town", "sleepy town", "tiny town"], .trope, "Small town", 0.55)
        add(["secret society", "hidden society", "secret order"], .trope, "Secret society", 0.6)
        add(["story within a story", "stories within stories", "tales within tales"], .trope, "Stories within stories", 0.65)
        add(["snarky", "sardonic", "sarcastic narrator"], .trope, "Snarky narrator", 0.5)
        add(["ensemble cast", "motley crew", "crew of misfits", "band of misfits"], .trope, "Ensemble cast", 0.55)
        add(["robot", "android", "sentient machine", "artificial intelligence"], .trope, "Robot companion", 0.45)
        add(["unlikely friendship", "unlikely friends", "unlikely allies", "unlikely alliance"], .trope, "Unlikely friendship", 0.65)
        add(["magical contest", "magical duel", "magic competition", "tournament of magic"], .trope, "Magical contest", 0.6)

        // Genres
        add(["dystopia", "dystopian", "totalitarian regime"], .genre, "Dystopian", 0.6)
        add(["detective", "whodunit", "murder mystery", "murder investigation", "investigates the murder"], .genre, "Mystery", 0.55)
        add(["thriller", "race against time", "serial killer"], .genre, "Thriller", 0.5)
        add(["haunted house", "ghost story", "horror", "supernatural terror"], .genre, "Horror", 0.5)
        add(["love story", "falls in love", "fall in love", "romance"], .genre, "Romance", 0.4)
        add(["memoir", "autobiography"], .genre, "Memoir", 0.65)
        add(["magical realism"], .genre, "Magical realism", 0.7)
        add(["cozy mystery"], .genre, "Cozy mystery", 0.7)
        add(["cozy fantasy", "low stakes fantasy", "low stakes"], .genre, "Cozy fantasy", 0.55)
        add(["historical fiction"], .genre, "Historical fiction", 0.7)
        add(["science fiction", "sci fi"], .genre, "Science fiction", 0.6)
        add(["fantasy"], .genre, "Fantasy", 0.55)

        // Moods
        add(["dreamlike", "dreamy", "surreal"], .mood, "Dreamy", 0.6)
        add(["atmospheric", "evocative", "brooding"], .mood, "Atmospheric", 0.55)
        add(["cozy", "cosy", "comforting", "heartwarming"], .mood, "Cozy", 0.6)
        add(["feel good", "uplifting", "hopeful"], .mood, "Hopeful", 0.55)
        add(["bittersweet"], .mood, "Bittersweet", 0.7)
        add(["whimsical", "whimsy", "fairy tale", "fairytale"], .mood, "Whimsical", 0.55)
        add(["dark", "darkly", "grim", "bleak"], .mood, "Dark", 0.4)
        add(["funny", "hilarious", "humorous", "wry"], .mood, "Funny", 0.55)
        add(["tense", "nail biting", "gripping", "suspenseful", "edge of your seat"], .mood, "Tense", 0.55)
        add(["heartbreaking", "devastating", "tearjerker", "moving"], .mood, "Emotional", 0.5)
        add(["melancholy", "sorrowful", "tragic"], .mood, "Sad", 0.5)
        add(["mysterious", "enigmatic", "unexplained"], .mood, "Mysterious", 0.5)
        add(["reflective", "meditative", "contemplative"], .mood, "Reflective", 0.55)
        add(["adventure", "adventurous", "expedition", "voyage", "swashbuckling"], .mood, "Adventurous", 0.5)
        add(["romantic", "passionate love"], .mood, "Romantic", 0.5)
        add(["lighthearted", "light hearted", "charming", "delightful"], .mood, "Lighthearted", 0.5)
        add(["relaxing", "gentle", "soothing"], .mood, "Relaxing", 0.45)
        add(["inspiring", "triumph"], .mood, "Inspiring", 0.5)

        // Pace
        add(["fast paced", "page turner", "breakneck", "propulsive", "relentless"], .pace, "Fast", 0.6)
        add(["slow paced", "unhurried", "leisurely", "meandering", "slow moving"], .pace, "Slow", 0.6)

        // Style
        add(["lyrical", "poetic prose", "luminous prose", "beautifully written"], .style, "Lyrical prose", 0.6)
        add(["epistolary"], .style, "Epistolary", 0.7)
        add(["letters", "diary", "journal entries", "journals", "journal"], .style, "Epistolary", 0.5)
        add(["multiple perspectives", "multiple points of view", "alternating perspectives", "interwoven stories", "several narrators"], .style, "Multiple POV", 0.6)
        add(["first person"], .style, "First person", 0.5)
        add(["nonlinear", "non linear", "across timelines", "dual timeline", "two timelines", "jumps between"], .style, "Non-linear", 0.6)
        add(["character driven", "character study"], .style, "Character-driven", 0.6)
        add(["plot driven"], .style, "Plot-driven", 0.6)
        add(["experimental", "unconventional form"], .style, "Experimental", 0.5)
        add(["witty", "wit"], .style, "Witty", 0.55)
        add(["dense", "sprawling", "doorstopper"], .style, "Dense", 0.4)
        add(["spare prose", "sparse prose", "minimalist"], .style, "Spare prose", 0.55)
        add(["descriptive", "richly detailed", "lush"], .style, "Descriptive", 0.45)

        // Settings
        add(["victorian"], .setting, "Victorian era", 0.65)
        add(["regency"], .setting, "Regency era", 0.65)
        add(["medieval", "middle ages", "knights"], .setting, "Medieval", 0.6)
        add(["ancient greece", "ancient rome", "ancient egypt", "bronze age", "olympus"], .setting, "Ancient world", 0.55)
        add(["space station", "orbital station"], .setting, "Space station", 0.65)
        add(["starship", "spaceship", "generation ship", "outer space", "galaxy", "interstellar", "space opera"], .setting, "Space", 0.55)
        add(["planet"], .setting, "Space", 0.45)
        add(["circus"], .setting, "Circus", 0.6)
        add(["library"], .setting, "Library", 0.5)
        add(["labyrinth", "maze", "endless halls"], .setting, "Labyrinth", 0.55)
        add(["desert", "dunes"], .setting, "Desert", 0.5)
        add(["alternate history", "alternate england"], .setting, "Alternate history", 0.65)
        add(["near future", "not too distant future"], .setting, "Near future", 0.6)
        add(["university", "college", "campus", "boarding school", "academy"], .setting, "Academia", 0.5)
        add(["ocean", "island", "pirate", "pirates", "sailing", "at sea", "the sea", "seafaring", "lighthouse"], .setting, "Sea", 0.5)
        add(["forest", "woods", "woodland"], .setting, "Forest", 0.5)
        add(["secondary world", "invented world", "imagined world"], .setting, "Secondary world", 0.5)

        // Themes
        add(["grief", "grieving", "mourning", "bereaved"], .theme, "Grief", 0.6)
        add(["identity", "finding herself", "finding himself", "who she really is", "who he really is"], .theme, "Identity", 0.5)
        add(["belonging", "outsider"], .theme, "Belonging", 0.5)
        add(["memory", "memories", "amnesia", "forgotten past"], .theme, "Memory", 0.55)
        add(["survival", "survive", "stranded", "last survivors"], .theme, "Survival", 0.5)
        add(["colonial", "colonization", "empire"], .theme, "Colonialism", 0.5)
        add(["faith", "religion", "religious", "divine"], .theme, "Faith", 0.5)
        add(["ambition", "ambitious", "rise to power"], .theme, "Ambition", 0.5)
        add(["political intrigue", "court intrigue", "throne"], .theme, "Power", 0.45)
        add(["nature", "wilderness", "ecology", "climate"], .theme, "Nature", 0.5)
        add(["friendship"], .theme, "Friendship", 0.5)
        add(["family secrets", "family saga", "siblings", "mother and daughter", "father and son"], .theme, "Family", 0.5)
        add(["true love", "love story"], .theme, "Love", 0.45)
        add(["hope"], .theme, "Hope", 0.5)
        return list
    }()
}

/// Turns Open Library subject headings into tags, using the vocabulary's aliases.
public enum SubjectTagger {
    public static func suggestions(from subjects: [String], vocabulary: TagVocabulary = .standard) -> [TagSuggestion] {
        var seen = Set<TagRef>()
        var results: [TagSuggestion] = []
        for subject in subjects {
            guard let tag = vocabulary.normalize(subject), seen.insert(tag).inserted else { continue }
            results.append(TagSuggestion(
                tag: tag, confidence: 0.5,
                reason: "Listed under “\(subject)” on Open Library", sources: [.subjects]
            ))
        }
        return results
    }
}

/// Builds the request sent to a language model: the allowed tags, and the book.
public struct SuggestionPrompt: Sendable {
    public let instructions: String
    public let prompt: String

    public static let promptFacets: [Facet] = [.genre, .trope, .theme, .mood, .pace, .style, .setting]

    public init(
        title: String, authors: [String], year: Int?, summary: String?, subjects: [String],
        vocabulary: TagVocabulary = .standard
    ) {
        self.instructions = """
        You tag books for a personal reading app. Choose only from the allowed tags the user lists. \
        Reply with one tag per line in the form "facet: Tag name", and nothing else. \
        Pick at most 8 tags that clearly fit. Skip any you are unsure about, and never invent a tag. \
        If you do not recognise the book and there is no description, reply with exactly NONE.
        """

        var lines: [String] = []
        lines.append("Book: \(title)")
        if !authors.isEmpty { lines.append("Author: \(authors.joined(separator: ", "))") }
        if let year { lines.append("First published: \(year)") }
        if !subjects.isEmpty { lines.append("Subjects: \(subjects.prefix(12).joined(separator: "; "))") }
        if let summary, !summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            lines.append("Description: \(String(summary.prefix(1200)))")
        } else {
            lines.append("Description: none available.")
        }
        lines.append("")
        lines.append("Allowed tags:")
        for facet in SuggestionPrompt.promptFacets {
            let names = vocabulary.tags(in: facet).map(\.name).joined(separator: ", ")
            lines.append("\(facet.rawValue): \(names)")
        }
        self.prompt = lines.joined(separator: "\n")
    }
}

/// Reads a language model's reply into known tags. Anything not in the vocabulary is dropped.
public enum ModelReplyParser {
    public static func parse(_ reply: String, vocabulary: TagVocabulary = .standard) -> [TagRef] {
        let trimmed = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.uppercased() != "NONE" else { return [] }

        var seen = Set<TagRef>()
        var tags: [TagRef] = []
        for piece in trimmed.components(separatedBy: CharacterSet(charactersIn: "\n,;")) {
            var text = piece
                .replacingOccurrences(of: #"^[\s\-\*\x{2022}\d\.\)]+"#, with: "", options: .regularExpression)
                .replacingOccurrences(of: #"\s*\(.*?\)"#, with: "", options: .regularExpression)
            text = text.trimmingCharacters(in: CharacterSet(charactersIn: " \t\"'`[]{}"))
            guard !text.isEmpty else { continue }

            var hint: Facet?
            if let colon = text.firstIndex(of: ":") {
                let word = text[..<colon].trimmingCharacters(in: CharacterSet(charactersIn: " \"'`*")).lowercased()
                hint = facet(named: word)
                text = String(text[text.index(after: colon)...]).trimmingCharacters(in: CharacterSet(charactersIn: " \"'`*"))
            }
            guard !text.isEmpty else { continue }
            if let tag = vocabulary.normalize(text, preferring: hint), seen.insert(tag).inserted {
                tags.append(tag)
            }
        }
        return tags
    }

    private static func facet(named word: String) -> Facet? {
        let singular = word.hasSuffix("s") ? String(word.dropLast()) : word
        return Facet.allCases.first { facet in
            [facet.rawValue, facet.displayName.lowercased()].contains { $0 == word || $0 == singular }
        }
    }
}

/// Combines suggestions from several sources into one short list.
public enum SuggestionMerger {
    static func cap(for facet: Facet) -> Int {
        switch facet {
        case .genre: return 2
        case .pace: return 1
        default: return 3
        }
    }

    /// Sources that agree raise a tag's confidence (1 − the chance every source is wrong).
    public static func merge(
        _ lists: [[TagSuggestion]],
        excluding: Set<TagRef> = [],
        limit: Int = 8,
        minimumConfidence: Double = 0.45
    ) -> [TagSuggestion] {
        var order: [TagRef] = []
        var miss: [TagRef: Double] = [:]
        var sources: [TagRef: Set<SuggestionSource>] = [:]
        var reasons: [TagRef: [String]] = [:]

        for list in lists {
            for suggestion in list {
                let tag = suggestion.tag
                if excluding.contains(tag) { continue }
                if miss[tag] == nil { order.append(tag) }
                let sure = min(max(suggestion.confidence, 0), 0.99)
                miss[tag, default: 1] *= (1 - sure)
                sources[tag, default: []].formUnion(suggestion.sources)
                if !suggestion.reason.isEmpty, !(reasons[tag] ?? []).contains(suggestion.reason) {
                    reasons[tag, default: []].append(suggestion.reason)
                }
            }
        }

        var merged: [TagSuggestion] = []
        for tag in order {
            let confidence = 1 - (miss[tag] ?? 1)
            guard confidence >= minimumConfidence else { continue }
            merged.append(TagSuggestion(
                tag: tag, confidence: confidence,
                reason: (reasons[tag] ?? []).prefix(2).joined(separator: " · "),
                sources: sources[tag] ?? []
            ))
        }
        merged.sort { $0.confidence == $1.confidence ? $0.tag < $1.tag : $0.confidence > $1.confidence }

        var counts: [Facet: Int] = [:]
        var result: [TagSuggestion] = []
        for suggestion in merged {
            let facet = suggestion.tag.facet
            guard counts[facet, default: 0] < cap(for: facet) else { continue }
            counts[facet, default: 0] += 1
            result.append(suggestion)
            if result.count == limit { break }
        }
        return result
    }
}
