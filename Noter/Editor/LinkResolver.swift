import Foundation

/// Turns a link clicked in the editor into a URL that `NSWorkspace` can open.
///
/// The package has already settled the scheme (see its `LinkPolicy`); what's
/// left is that people write spaces and unicode that a URL can't hold.
enum LinkResolver {
    static func url(for destination: String) -> URL? {
        guard let url = URL(string: encodingInvalidCharacters(in: destination)) else { return nil }
        let isWeb = ["http", "https"].contains(url.scheme?.lowercased())
        if isWeb, url.host()?.isEmpty ?? true {
            return nil
        }
        return url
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
