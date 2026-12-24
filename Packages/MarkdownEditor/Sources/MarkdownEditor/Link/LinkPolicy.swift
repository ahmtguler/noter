import Foundation

/// Decides whether a link clicked in a note may be opened, and as what.
///
/// Notes are plain files in a vault that may be synced or shared, so their
/// contents are not necessarily authored by the person clicking. A `file://`
/// link would open an arbitrary local file with its default handler on a single
/// click, with no confirmation. The package decides what counts as a link
/// click, so it filters here rather than trusting every host to.
enum LinkPolicy {
    private static let allowedSchemes: Set<String> = ["http", "https", "mailto"]

    /// Returns the absolute URL to open, or nil if the link is blocked.
    ///
    /// Works on the text rather than on `URL.scheme`, which reads the host of
    /// `localhost:3000` as a scheme and gives no answer at all for a string it
    /// can't parse.
    static func resolve(_ link: String) -> String? {
        let trimmed = link.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        // URL parsers skip these, so they can disguise a scheme.
        let hasControlCharacter = trimmed.unicodeScalars.contains { $0.value < 0x20 || $0.value == 0x7F }
        guard !hasControlCharacter else { return nil }

        if !startsWithHostAndPort(trimmed), let scheme = scheme(of: trimmed) {
            return allowedSchemes.contains(scheme) ? trimmed : nil
        }
        if trimmed.hasPrefix("//") {
            return "https:" + trimmed
        }
        if trimmed.wholeMatch(of: /[^@\/:?#]+@[^@\/:?#]+\.[^@\/:?#]+/) != nil {
            return "mailto:" + trimmed
        }
        // Local development servers rarely speak TLS.
        return (isLoopback(trimmed) ? "http://" : "https://") + trimmed
    }

    private static func scheme(of link: String) -> String? {
        guard let match = link.prefixMatch(of: /([A-Za-z][A-Za-z0-9+.\-]*):/) else { return nil }
        return match.1.lowercased()
    }

    /// Whether a link is written without a scheme but with a port, such as
    /// `example.com:8080/x`. Single words other than `localhost` don't count:
    /// `tel:911` has the same shape.
    private static func startsWithHostAndPort(_ link: String) -> Bool {
        guard let match = link.prefixMatch(of: /([A-Za-z0-9.\-]+):[0-9]{1,5}(?:[\/?#]|$)/) else { return false }
        return match.1.lowercased() == "localhost" || match.1.contains(".")
    }

    private static func isLoopback(_ link: String) -> Bool {
        let host = link.prefix { !":/?#".contains($0) }.lowercased()
        return host == "localhost" || host == "127.0.0.1"
    }
}
