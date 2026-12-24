import Foundation

enum Slugify {
    static let maxLength = 80

    private static let invalidFilenameChars = CharacterSet(charactersIn: "/:\\?<>|*\"")

    /// Returns the human-readable title from a markdown body — first non-empty line
    /// after any YAML frontmatter, with leading heading markers (`#`, `##`, …) stripped.
    static func title(from body: String) -> String {
        guard let line = titleLine(in: body) else { return "" }
        return String(line)
            .replacingOccurrences(of: #"^#{1,6}\s+"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }

    /// The line the title comes from, as a slice of `body` so callers can also
    /// replace it in place. Nil when there is no text outside the frontmatter.
    private static func titleLine(in body: String) -> Substring? {
        var rest = contentAfterFrontmatter(in: body)
        while !rest.isEmpty {
            let line = takeLine(from: &rest)
            if !line.trimmingCharacters(in: .whitespaces).isEmpty {
                return line
            }
        }
        return nil
    }

    /// `body` without a leading `---` … `---` block. Obsidian writes one for
    /// note properties, and taking its fence for the title renamed the file to
    /// `---.md`. As in Obsidian, it only counts from the very first line, and a
    /// block that is never closed is ordinary text.
    private static func contentAfterFrontmatter(in body: String) -> Substring {
        var rest = body[...]
        guard isFrontmatterFence(takeLine(from: &rest)) else { return body[...] }
        while !rest.isEmpty {
            if isFrontmatterFence(takeLine(from: &rest)) {
                return rest
            }
        }
        return body[...]
    }

    private static func isFrontmatterFence(_ line: Substring) -> Bool {
        line.hasPrefix("---") && line.dropFirst(3).allSatisfy(\.isWhitespace)
    }

    /// Removes the first line from `text` and returns it without its newline.
    /// One line at a time because titles are derived on every redraw, and
    /// splitting a whole note to read its first line adds up over a list.
    private static func takeLine(from text: inout Substring) -> Substring {
        let line = text.prefix { !$0.isNewline }
        text = text[line.endIndex...].dropFirst()
        return line
    }

    /// Returns a copy of `body` with the title line marked as a duplicate so
    /// the new note is visually distinct from the source in the switcher /
    /// trash. The title line is suffixed with ` (copy)`; if it
    /// already ends in `(copy)` or `(copy N)`, the counter increments —
    /// matches how Finder names duplicates. Heading markers (`# `, `## `…)
    /// stay where they are; the suffix lands on the text portion.
    static func bodyMarkedAsDuplicate(_ body: String) -> String {
        guard let line = titleLine(in: body) else {
            // Nothing but frontmatter, or nothing at all.
            let hasFrontmatter = contentAfterFrontmatter(in: body).startIndex != body.startIndex
            guard hasFrontmatter else { return "(copy)" }
            return body + (body.last?.isNewline == true ? "" : "\n") + "(copy)"
        }
        return body.replacingCharacters(in: line.startIndex ..< line.endIndex, with: duplicateLine(String(line)))
    }

    private static func duplicateLine(_ line: String) -> String {
        let pattern = #"^(\s*#{1,6}\s+)?(.*)$"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return line + " (copy)"
        }
        let ns = line as NSString
        let fullRange = NSRange(location: 0, length: ns.length)
        guard let match = regex.firstMatch(in: line, range: fullRange) else {
            return line + " (copy)"
        }
        let headingPrefix = match.range(at: 1).location == NSNotFound
            ? "" : ns.substring(with: match.range(at: 1))
        let text = ns.substring(with: match.range(at: 2))
        return headingPrefix + suffixAsDuplicate(text)
    }

    private static func suffixAsDuplicate(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty {
            return "(copy)"
        }
        let copyPattern = #"^(.+?)\s*\(copy(?:\s+(\d+))?\)\s*$"#
        if let regex = try? NSRegularExpression(pattern: copyPattern) {
            let range = NSRange(location: 0, length: (trimmed as NSString).length)
            if let match = regex.firstMatch(in: trimmed, range: range) {
                let ns = trimmed as NSString
                let base = ns.substring(with: match.range(at: 1))
                let bumped: Int = if match.range(at: 2).location != NSNotFound {
                    (Int(ns.substring(with: match.range(at: 2))) ?? 1) + 1
                } else {
                    2
                }
                return "\(base) (copy \(bumped))"
            }
        }
        return "\(trimmed) (copy)"
    }

    /// Returns a filesystem-safe slug derived from a markdown body. Falls back to "Untitled".
    static func filename(from body: String) -> String {
        // 1. Collapse runs of any whitespace (tab, NBSP, multiple spaces) to a single space.
        // 2. Drop invalid filename chars, remaining sub-space control chars, and
        //    code points Unicode hasn't assigned, which APFS refuses in a name.
        // 3. Drop leading dots: they make the file hidden, and `NoteStore.reload`
        //    skips hidden files, so the note would vanish from the app.
        // 4. Trim, cap to maxLength characters and to what the file system takes.
        let collapsed = title(from: body)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        let scalars = collapsed.unicodeScalars
            .filter { scalar in
                !invalidFilenameChars.contains(scalar) && scalar.value >= 0x20
                    && scalar.properties.generalCategory != .unassigned
            }
            .drop { $0 == "." || $0.properties.isWhitespace }
        let cleaned = String(String.UnicodeScalarView(scalars)).trimmingCharacters(in: .whitespaces)
        let capped = truncated(String(cleaned.prefix(maxLength)), toFit: maxStemLength)
        return capped.isEmpty ? "Untitled" : capped
    }

    // MARK: - File name length

    /// The most a single path component may hold.
    static let maxComponentLength = 255

    /// Leaves room for the extension and a two-digit collision counter.
    static let maxStemLength = maxComponentLength - " 99.md".utf8.count

    /// Shortens `name` to `limit` a whole character at a time, so an emoji or
    /// accented letter is dropped rather than cut in half.
    static func truncated(_ name: String, toFit limit: Int) -> String {
        guard storedLength(of: name) > limit else { return name }
        var shortened = name
        while storedLength(of: shortened) > limit {
            shortened.removeLast()
        }
        return shortened.trimmingCharacters(in: .whitespaces)
    }

    /// The length file systems hold `name` to. Most count UTF-8 bytes, which is
    /// what a synced vault meets elsewhere; APFS counts UTF-16 units of the
    /// *decomposed* name, which can be the longer of the two for some scripts.
    private static func storedLength(of name: String) -> Int {
        max(name.utf8.count, name.decomposedStringWithCanonicalMapping.utf16.count)
    }

    // MARK: - Conflict copies

    static let conflictSuffix = " (conflict)"

    /// The " (conflict)" or " (conflict) 2" that ends the file name of a version
    /// `NoteStore.save` set aside, or nil for any other name.
    static func conflictMarker(in stem: String) -> String? {
        stem.range(of: #" \(conflict\)( \d+)?$"#, options: .regularExpression)
            .map { String(stem[$0]) }
    }
}
