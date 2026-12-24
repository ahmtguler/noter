import Foundation

/// Turns whatever sits between a Markdown link's parentheses into a URL that
/// `NSWorkspace` can open.
///
/// People write links the way they say them (`google.com`, `localhost:3000`,
/// `me@example.com`), and `NSWorkspace.open` rejects anything without a scheme.
enum LinkResolver {
    /// Schemes with no `//` whose remainder can be all digits, which would
    /// otherwise read as `host:port`.
    private static let numericSchemes: Set = ["tel", "sms", "facetime", "facetime-audio"]

    static func url(for destination: String) -> URL? {
        let trimmed = destination.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard let url = URL(string: encodingInvalidCharacters(in: withScheme(trimmed))) else { return nil }
        let isWeb = ["http", "https"].contains(url.scheme?.lowercased())
        if isWeb, url.host()?.isEmpty ?? true {
            return nil
        }
        return url
    }

    private static func withScheme(_ link: String) -> String {
        if hasScheme(link) {
            return link
        }
        if link.hasPrefix("//") {
            return "https:" + link
        }
        if link.wholeMatch(of: /[^\s\/@:?#]+@[^\s\/@:?#]+\.[^\s\/@:?#]+/) != nil {
            return "mailto:" + link
        }
        // Dev servers on this machine rarely have a certificate.
        let isLocal = link.prefixMatch(of: /(?i:localhost|127\.0\.0\.1)(?:[:\/?#]|$)/) != nil
        return (isLocal ? "http://" : "https://") + link
    }

    /// `localhost:3000` and `mailto:a@b.c` have the same shape, so a colon only
    /// marks a scheme when what follows isn't a port number.
    private static func hasScheme(_ link: String) -> Bool {
        guard let match = link.prefixMatch(of: /([A-Za-z][A-Za-z0-9+.\-]*):/) else { return false }
        if numericSchemes.contains(match.1.lowercased()) {
            return true
        }
        return link[match.range.upperBound...].prefixMatch(of: /\d{1,5}(?:[\/?#]|$)/) == nil
    }

    /// Escapes what a URL can't hold while leaving existing escapes alone.
    ///
    /// `URL(string:)` escapes too, but all or nothing: one raw space makes it
    /// turn a neighbouring `%20` into `%2520`. The host is left for it to
    /// handle, because international names need punycode, not percent escapes.
    private static func encodingInvalidCharacters(in link: String) -> String {
        let hostEnd = link.prefixMatch(of: /[^:]+:\/\/[^\/?#]*/)?.range.upperBound ?? link.startIndex
        let rest = String(link[hostEnd...])
            .replacing(/%(?![0-9A-Fa-f]{2})/, with: "%25")
        let allowed = CharacterSet.urlQueryAllowed.union(CharacterSet(charactersIn: "#%"))
        let encoded = rest.addingPercentEncoding(withAllowedCharacters: allowed) ?? rest
        return link[..<hostEnd] + encoded
    }
}
