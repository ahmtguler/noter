import Foundation

/// What the popup's title bar says about the open note.
struct PopupTitle: Equatable {
    let full: String
    /// Capped by character count rather than left to truncation, which varies
    /// with the window's width.
    let display: String

    private static let limit = 30

    var isShortened: Bool {
        full != display
    }

    /// Follows the text being edited. `Note.title` is a snapshot that only
    /// changes when the file is renamed, so it lagged behind the first line.
    init(body: String, filename: String?) {
        let title = Slugify.title(from: body)
        // A conflict copy has the same first line as the original, so its marker
        // is what tells the two apart. It survives shortening for that reason.
        let marker = filename.flatMap(Slugify.conflictMarker(in:)) ?? ""
        var name = title.isEmpty ? filename ?? "New note" : title
        if !marker.isEmpty, name.hasSuffix(marker) {
            name.removeLast(marker.count)
        }
        full = name + marker
        display = full.count <= Self.limit
            ? full
            : name.prefix(Self.limit - 2 - marker.count) + "…" + marker
    }
}
