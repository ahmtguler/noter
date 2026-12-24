import Foundation

struct Note: Identifiable, Equatable {
    var url: URL
    var body: String
    var modifiedAt: Date
    var openedAt: Date?

    var id: URL {
        url
    }

    var title: String {
        let stem = url.deletingPathExtension().lastPathComponent
        let derived = Slugify.title(from: body)
        if derived.isEmpty {
            return stem
        }
        // A conflict copy has the same first line as the note it came from, so
        // only the file name can tell the two apart in a list.
        if let marker = Slugify.conflictMarker(in: stem), !derived.hasSuffix(marker) {
            return derived + marker
        }
        return derived
    }

    var characterCount: Int {
        body.count
    }
}
