import Foundation

/// The ⌘P switcher's matching, kept out of the view so it can be tested.
enum NoteSearch {
    struct Match: Identifiable {
        let note: Note
        /// A one-line excerpt around the hit when only the body matched. Nil for
        /// title hits, where the row already shows what matched.
        let snippet: String?

        var id: URL {
            note.url
        }
    }

    /// Notes matching `query`, best first. A fuzzy title match always beats a
    /// body match, and recency breaks ties. Pinned notes then float to the top,
    /// keeping that order within each group. A blank query lists every note.
    static func matches(in notes: [Note], query: String, isPinned: (URL) -> Bool) -> [Match] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let ranked = notes
            .compactMap { rank($0, for: trimmed) }
            .sorted { lhs, rhs in
                if lhs.score != rhs.score {
                    return lhs.score > rhs.score
                }
                return recency(of: lhs.match.note) > recency(of: rhs.match.note)
            }
            .map(\.match)
        let pinned = Set(ranked.map(\.id).filter(isPinned))
        return ranked.filter { pinned.contains($0.id) } + ranked.filter { !pinned.contains($0.id) }
    }

    private static func rank(_ note: Note, for query: String) -> (match: Match, score: Int)? {
        if query.isEmpty {
            return (Match(note: note, snippet: nil), 0)
        }
        if let titleScore = FuzzyMatcher.score(query: query, in: note.title) {
            return (Match(note: note, snippet: nil), titleScore + 1000)
        }
        // Same comparison as `localizedCaseInsensitiveContains`, but keeping the range.
        guard let hit = note.body.range(of: query, options: .caseInsensitive, locale: .current) else {
            return nil
        }
        return (Match(note: note, snippet: snippet(around: hit, in: note.body)), 100)
    }

    private static func recency(of note: Note) -> Date {
        note.openedAt ?? note.modifiedAt
    }

    // MARK: - Snippets

    private static let snippetLength = 90
    /// Little enough that the hit is still visible when a narrow row cuts off
    /// the end of the snippet.
    private static let snippetLead = 24

    /// The line `hit` is on, cut to `snippetLength` around it, with an ellipsis
    /// wherever text was left out.
    private static func snippet(around hit: Range<String.Index>, in body: String) -> String {
        let before = body[..<hit.lowerBound]
        let lineStart = before.lastIndex(where: \.isNewline).map { body.index(after: $0) } ?? body.startIndex
        let fromLineStart = body[lineStart...]

        let hitOffset = body.distance(from: lineStart, to: hit.lowerBound)
        let skipped = max(0, hitOffset - snippetLead)
        let line = fromLineStart.dropFirst(skipped).prefix { !$0.isNewline }
        let shown = line.prefix(snippetLength)

        let text = shown
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        return (skipped > 0 ? "…" : "") + text + (shown.endIndex < line.endIndex ? "…" : "")
    }
}
