import Foundation

/// Asking Claude to tag a book. This builds the request and reads the reply; the app sends it.
public enum ClaudeTagging {
    public static let endpoint = URL(string: "https://api.anthropic.com/v1/messages")!
    public static let apiVersion = "2023-06-01"

    static let facets: [Facet] = [.genre, .trope, .theme, .mood, .pace, .style, .setting]

    public static let instructions = """
    You are a careful librarian tagging books for one reader's personal library app. \
    Use what you know about the book as well as the description you are given, but never invent plot \
    or details you are not sure of. If you do not recognise the book and the description is thin, return no tags.

    Choose 5 to 10 tags that would help this reader find books that feel like this one. Prefer tags from the \
    allowed lists. You may add up to 4 tags of your own when something distinctive is missing from the lists \
    (for example a precise trope, theme, setting or style such as "Locked-room mystery" or "Unreliable narrator"), \
    written the way a reader would search for it: short, specific, capitalised like a title.

    Rules: at most 2 genres and at most 1 pace. Pick only tags that clearly fit, and favour the distinctive over \
    the generic (skip "Fiction" or "Book"). Mood, style and pace should describe how the book feels to read. \
    For each tag give a "why": a short phrase (under 12 words) about this book that justifies it, with no spoilers.
    """

    public static func schema() -> [String: Any] {
        [
            "type": "object",
            "properties": [
                "tags": [
                    "type": "array",
                    "items": [
                        "type": "object",
                        "properties": [
                            "facet": ["type": "string", "enum": facets.map(\.rawValue)],
                            "name": ["type": "string"],
                            "why": ["type": "string"]
                        ],
                        "required": ["facet", "name", "why"],
                        "additionalProperties": false
                    ]
                ]
            ],
            "required": ["tags"],
            "additionalProperties": false
        ]
    }

    public static func userPrompt(
        title: String, authors: [String], year: Int?, summary: String?, subjects: [String],
        readerTags: [String], vocabulary: TagVocabulary = .standard
    ) -> String {
        var lines: [String] = ["Book: \(title)"]
        if !authors.isEmpty { lines.append("Author: \(authors.joined(separator: ", "))") }
        if let year { lines.append("First published: \(year)") }
        if !subjects.isEmpty { lines.append("Subjects: \(subjects.prefix(12).joined(separator: "; "))") }
        if !readerTags.isEmpty { lines.append("Tags other readers gave it: \(readerTags.prefix(24).joined(separator: ", "))") }
        if let summary, !summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            lines.append("Description: \(String(summary.prefix(1500)))")
        } else {
            lines.append("Description: none available.")
        }
        lines.append("")
        lines.append("Allowed tags:")
        for facet in facets {
            lines.append("\(facet.rawValue): " + vocabulary.tags(in: facet).map(\.name).joined(separator: ", "))
        }
        return lines.joined(separator: "\n")
    }

    /// The JSON body for POST /v1/messages. `withFallbacks` asks the API to retry on another model
    /// when a safety check declines the request.
    public static func requestBody(model: String, prompt: String, withFallbacks: Bool) -> Data? {
        var body: [String: Any] = [
            "model": model,
            "max_tokens": 4096,
            "system": instructions,
            "messages": [["role": "user", "content": prompt]],
            "output_config": ["format": ["type": "json_schema", "schema": schema()]]
        ]
        if withFallbacks { body["fallbacks"] = "default" }
        return try? JSONSerialization.data(withJSONObject: body)
    }

    public struct Result: Sendable, Equatable {
        public let suggestions: [TagSuggestion]
        public let refused: Bool
    }

    /// Reads a Messages API response. Nil when it isn't one we can read.
    public static func parse(_ data: Data, vocabulary: TagVocabulary = .standard) -> Result? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        if (root["stop_reason"] as? String) == "refusal" { return Result(suggestions: [], refused: true) }
        guard let blocks = root["content"] as? [[String: Any]] else { return nil }
        guard let text = blocks.first(where: { ($0["type"] as? String) == "text" })?["text"] as? String,
              let raw = text.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: raw) as? [String: Any],
              let items = object["tags"] as? [[String: Any]] else { return nil }

        var seen = Set<TagRef>()
        var found: [TagSuggestion] = []
        var customs = 0
        var genres = 0
        var paces = 0
        for item in items {
            guard let facetName = item["facet"] as? String, let facet = Facet(rawValue: facetName),
                  facets.contains(facet),
                  let name = (item["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty
            else { continue }
            if facet == .genre, genres >= 2 { continue }
            if facet == .pace, paces >= 1 { continue }

            let known = vocabulary.normalize(name, preferring: facet)
            var tag = known
            if tag == nil {
                guard customs < 4, name.count <= 40, let made = vocabulary.normalizeOrCustom(name, preferring: facet) else { continue }
                tag = made
                customs += 1
            }
            guard let tag, seen.insert(tag).inserted else { continue }
            if facet == .genre { genres += 1 }
            if facet == .pace { paces += 1 }
            let why = (item["why"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            found.append(TagSuggestion(
                tag: tag,
                confidence: known == nil ? 0.7 : 0.85,
                reason: why.isEmpty ? "Suggested by Claude" : why,
                sources: [.claude]
            ))
        }
        return Result(suggestions: found, refused: false)
    }
}
