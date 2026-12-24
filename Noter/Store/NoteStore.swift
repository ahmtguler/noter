import Combine
import Foundation

/// Owns the in-memory list of notes and persists them as `.md` files in `folder`.
/// All mutations are synchronous; debouncing is the caller's responsibility.
@MainActor
final class NoteStore: ObservableObject {
    @Published private(set) var notes: [Note] = []
    /// Set of pinned-note file paths. Mirrored to UserDefaults under
    /// `SettingsKey.pinnedNotes` so the choice survives across launches.
    @Published private(set) var pinnedPaths: Set<String> = []

    let folder: URL
    private let fileManager: FileManager
    private let defaults: UserDefaults

    init(
        folder: URL,
        fileManager: FileManager = .default,
        defaults: UserDefaults = .standard
    ) throws {
        self.folder = folder
        self.fileManager = fileManager
        self.defaults = defaults
        try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: trashFolder, withIntermediateDirectories: true)
        migrateLegacyTrashIfNeeded()
        purgeExpiredTrash()
        let paths = (defaults.array(forKey: SettingsKey.pinnedNotes) as? [String]) ?? []
        pinnedPaths = Set(paths)
        try reload()
    }

    /// Soft-deleted notes live here until purged. Nested inside the notes
    /// subfolder so everything Noter-related stays in a single umbrella
    /// folder the user picks. `reload()` lists `.md` files non-recursively,
    /// so files in this subfolder don't show up as live notes.
    var trashFolder: URL {
        folder.appendingPathComponent("Recently Deleted")
    }

    /// How long a soft-deleted note lives in `trashFolder` before being
    /// permanently removed. 14 days.
    private let trashTTL: TimeInterval = 14 * 24 * 60 * 60

    /// Prior versions stored the trash folder as a sibling of the notes
    /// subfolder. Move notes from there into the nested location so users don't
    /// lose recent trash on upgrade.
    ///
    /// That sibling sits in the user's own vault under a name they might have
    /// picked themselves, so only markdown files are taken. Each is restamped
    /// first: its mtime predates the move, and the purge that follows would
    /// otherwise permanently delete anything not edited in the last 14 days.
    private func migrateLegacyTrashIfNeeded() {
        let legacy = folder.deletingLastPathComponent()
            .appendingPathComponent("Recently Deleted")
        // The user can name the notes subfolder "Recently Deleted" too, and then
        // this path is the live folder.
        guard !isSameItem(legacy, folder) else { return }
        let items = markdownFiles(in: legacy)
        guard !items.isEmpty else { return }
        for item in items {
            do {
                try fileManager.setAttributes([.modificationDate: Date()], ofItemAtPath: item.path)
                try fileManager.moveItem(at: item, to: uniqueTrashURL(for: item.lastPathComponent))
            } catch {
                NSLog("[Noter] could not migrate \(item.lastPathComponent) from the old trash: \(error)")
            }
        }
        if (try? fileManager.contentsOfDirectory(atPath: legacy.path).isEmpty) == true {
            try? fileManager.removeItem(at: legacy)
        }
    }

    /// Regular `.md` files directly inside `directory`; empty if it can't be read.
    private func markdownFiles(in directory: URL) -> [URL] {
        let contents = try? fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey],
            options: [.skipsHiddenFiles, .skipsSubdirectoryDescendants]
        )
        return (contents ?? []).filter { url in
            guard url.pathExtension.lowercased() == "md" else { return false }
            return (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true
        }
    }

    /// Whether two paths lead to the same item on disk, which differently-cased
    /// paths do on a case-insensitive volume.
    private func isSameItem(_ lhs: URL, _ rhs: URL) -> Bool {
        guard let left = try? fileManager.attributesOfItem(atPath: lhs.path),
              let right = try? fileManager.attributesOfItem(atPath: rhs.path),
              let leftFile = left[.systemFileNumber] as? Int,
              let leftVolume = left[.systemNumber] as? Int
        else { return false }
        return leftFile == right[.systemFileNumber] as? Int && leftVolume == right[.systemNumber] as? Int
    }

    func reload() throws {
        purgeExpiredTrash()
        let contents = try fileManager.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles, .skipsSubdirectoryDescendants]
        )
        notes = contents
            .filter { $0.pathExtension.lowercased() == "md" }
            .compactMap { url in
                guard let body = try? String(contentsOf: url, encoding: .utf8) else { return nil }
                let modifiedAt = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?
                    .contentModificationDate ?? .distantPast
                return Note(url: url, body: body, modifiedAt: modifiedAt, openedAt: nil)
            }
            .sorted { $0.modifiedAt > $1.modifiedAt }
    }

    @discardableResult
    func createNote(initialBody: String = "") throws -> Note {
        let url = uniqueURL(for: Slugify.filename(from: initialBody))
        try initialBody.write(to: url, atomically: true, encoding: .utf8)
        let note = Note(url: url, body: initialBody, modifiedAt: Date(), openedAt: Date())
        notes.insert(note, at: 0)
        return note
    }

    /// Saves `body` for the note currently at `url`. If the slug derived from the new body
    /// differs from the current filename, the file is renamed (with collision suffixes).
    /// Returns the final URL of the note after any rename.
    @discardableResult
    func save(_ body: String, at url: URL) throws -> URL {
        let desiredSlug = Slugify.filename(from: body)
        let currentSlug = url.deletingPathExtension().lastPathComponent
        let finalURL: URL = if desiredSlug == currentSlug {
            url
        } else {
            uniqueURL(for: desiredSlug, excluding: url)
        }

        try body.write(to: finalURL, atomically: true, encoding: .utf8)
        if finalURL != url, fileManager.fileExists(atPath: url.path) {
            try fileManager.removeItem(at: url)
        }

        if let index = notes.firstIndex(where: { $0.url == url }) {
            notes[index].url = finalURL
            notes[index].body = body
            notes[index].modifiedAt = Date()
        }
        if finalURL != url, pinnedPaths.remove(url.path) != nil {
            pinnedPaths.insert(finalURL.path)
            persistPins()
        }
        return finalURL
    }

    func markOpened(_ url: URL) {
        guard let index = notes.firstIndex(where: { $0.url == url }) else { return }
        notes[index].openedAt = Date()
    }

    /// Soft-delete: moves the note to `Recently Deleted/`. The file's mtime
    /// is set to "now" by the move (or by an explicit touch if the move
    /// didn't update it on this filesystem) — that timestamp is what the
    /// 14-day purge reads. Note: file already gone from disk → idempotent.
    func delete(_ url: URL) throws {
        try fileManager.createDirectory(at: trashFolder, withIntermediateDirectories: true)
        if fileManager.fileExists(atPath: url.path) {
            let dest = uniqueTrashURL(for: url.lastPathComponent)
            try fileManager.moveItem(at: url, to: dest)
            // Stamp the trash file's mtime so the TTL counts from "deleted at".
            try? fileManager.setAttributes(
                [.modificationDate: Date()],
                ofItemAtPath: dest.path
            )
        }
        notes.removeAll { $0.url == url }
        if pinnedPaths.remove(url.path) != nil {
            persistPins()
        }
    }

    /// In-memory snapshot of the trash folder. Recomputed on demand —
    /// callers should refresh after restore/purge to redraw the list.
    func trashedNotes() -> [Note] {
        markdownFiles(in: trashFolder)
            .compactMap { url in
                guard let body = try? String(contentsOf: url, encoding: .utf8) else { return nil }
                let mtime = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?
                    .contentModificationDate ?? .distantPast
                return Note(url: url, body: body, modifiedAt: mtime, openedAt: nil)
            }
            .sorted { $0.modifiedAt > $1.modifiedAt }
    }

    /// How many notes are in the trash, without reading their bodies.
    var trashedCount: Int {
        markdownFiles(in: trashFolder).count
    }

    /// Move a trashed note back into the live folder and re-index it.
    /// Filename collisions get a numeric suffix.
    @discardableResult
    func restoreTrashed(_ url: URL) throws -> Note {
        let stem = url.deletingPathExtension().lastPathComponent
        let dest = uniqueURL(for: stem)
        try fileManager.moveItem(at: url, to: dest)
        let body = (try? String(contentsOf: dest, encoding: .utf8)) ?? ""
        let mtime = (try? dest.resourceValues(forKeys: [.contentModificationDateKey]))?
            .contentModificationDate ?? Date()
        let note = Note(url: dest, body: body, modifiedAt: mtime, openedAt: nil)
        notes.insert(note, at: 0)
        return note
    }

    /// Permanently remove a single trashed file (no TTL wait).
    func permanentlyDeleteTrashed(_ url: URL) throws {
        if fileManager.fileExists(atPath: url.path) {
            try fileManager.removeItem(at: url)
        }
    }

    /// Removes notes in `trashFolder` whose mtime is older than `trashTTL`.
    /// Anything that isn't a markdown file wasn't put there by Noter and stays.
    /// Called on init and from `reload()` so it runs at every panel show.
    func purgeExpiredTrash() {
        let cutoff = Date().addingTimeInterval(-trashTTL)
        for item in markdownFiles(in: trashFolder) {
            let mtime = (try? item.resourceValues(forKeys: [.contentModificationDateKey]))?
                .contentModificationDate
            guard let mtime, mtime < cutoff else { continue }
            try? fileManager.removeItem(at: item)
        }
    }

    private func uniqueTrashURL(for filename: String) -> URL {
        let base = trashFolder.appendingPathComponent(filename)
        if !fileManager.fileExists(atPath: base.path) {
            return base
        }
        let stem = (filename as NSString).deletingPathExtension
        let ext = (filename as NSString).pathExtension
        var counter = 2
        while true {
            let candidate = trashFolder.appendingPathComponent(
                ext.isEmpty ? "\(stem) \(counter)" : "\(stem) \(counter).\(ext)"
            )
            if !fileManager.fileExists(atPath: candidate.path) {
                return candidate
            }
            counter += 1
        }
    }

    /// Creates a copy of the note's body as a new `.md` file. The duplicate's
    /// title line gets a `(copy)` suffix (or `(copy 2)`, … if it's already a
    /// copy) so the user can tell the new note apart from the original. The
    /// filename auto-derives from that title via the regular slug flow.
    @discardableResult
    func duplicate(_ url: URL) throws -> Note {
        guard let source = notes.first(where: { $0.url == url }) else {
            throw NSError(domain: "NoteStore", code: 1)
        }
        let duplicatedBody = Slugify.bodyMarkedAsDuplicate(source.body)
        return try createNote(initialBody: duplicatedBody)
    }

    func isPinned(_ url: URL) -> Bool {
        pinnedPaths.contains(url.path)
    }

    func togglePin(_ url: URL) {
        // Belt-and-suspenders: explicit `objectWillChange.send()` plus a
        // full reassignment to a new Set value. Either alone *should* fire
        // SwiftUI's @Published invalidation, but observed cases where
        // mutating Set members on a `private(set) @Published` doesn't
        // visibly redraw observers — forcing a brand-new value side-steps
        // the issue and leaves no doubt.
        objectWillChange.send()
        var next = pinnedPaths
        if next.contains(url.path) {
            next.remove(url.path)
        } else {
            next.insert(url.path)
        }
        pinnedPaths = next
        persistPins()
    }

    private func persistPins() {
        defaults.set(Array(pinnedPaths), forKey: SettingsKey.pinnedNotes)
    }

    private func uniqueURL(for slug: String, excluding existing: URL? = nil) -> URL {
        let base = folder.appendingPathComponent(slug).appendingPathExtension("md")
        if !fileManager.fileExists(atPath: base.path) || base == existing {
            return base
        }
        var counter = 2
        while true {
            let candidate = folder
                .appendingPathComponent("\(slug) \(counter)")
                .appendingPathExtension("md")
            if !fileManager.fileExists(atPath: candidate.path) || candidate == existing {
                return candidate
            }
            counter += 1
        }
    }
}
