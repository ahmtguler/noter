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
                try fileManager.moveItem(at: item, to: uniqueTrashURL(for: item))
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
        // The file system doesn't know when a note was last opened here, and the
        // switcher orders by it, so carry it over.
        let openedAt = notes.reduce(into: [URL: Date]()) { $0[$1.url] = $1.openedAt }
        notes = contents
            .filter { $0.pathExtension.lowercased() == "md" }
            // Listed URLs escape characters such as ";" that appending a path
            // component leaves alone, so the same file would compare unequal to
            // the URL it was saved under and look deleted.
            .map { folder.appendingPathComponent($0.lastPathComponent) }
            .compactMap { url in
                guard var note = loadNote(at: url) else { return nil }
                note.openedAt = openedAt[url]
                return note
            }
            .sorted { $0.modifiedAt > $1.modifiedAt }
    }

    /// Reads a note from disk; nil if it isn't UTF-8 text.
    private func loadNote(at url: URL) -> Note? {
        guard let body = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        let modifiedAt = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?
            .contentModificationDate ?? .distantPast
        return Note(url: url, body: body, modifiedAt: modifiedAt, openedAt: nil)
    }

    @discardableResult
    func createNote(initialBody: String = "") throws -> Note {
        let url = uniqueURL(in: folder, stem: Slugify.filename(from: initialBody))
        try initialBody.write(to: url, atomically: true, encoding: .utf8)
        let note = Note(url: url, body: initialBody, modifiedAt: Date(), openedAt: Date())
        notes.insert(note, at: 0)
        return note
    }

    /// Saves `body` for the note currently at `url`. If the slug derived from the new body
    /// differs from the current filename, the file is renamed (with collision suffixes).
    /// Returns the final URL of the note after any rename.
    ///
    /// `known` is the content the caller last loaded or saved, and defaults to
    /// the store's copy. When the file no longer matches it, something else
    /// wrote to the note in the meantime, and that version is kept as a sibling
    /// "(conflict)" note. A caller holding unsaved edits must pass its own: a
    /// reload moves the store's copy on to the external version.
    @discardableResult
    func save(_ body: String, at url: URL, replacing known: String? = nil) throws -> URL {
        let previous = known ?? notes.first { $0.url == url }?.body
        let conflict = try setAsideExternalVersion(at: url, known: previous, replacement: body)
        do {
            // An atomic write to a symlink would replace the link itself.
            try body.write(to: url.resolvingSymlinksInPath(), atomically: true, encoding: .utf8)
        } catch {
            // The external version is still in place, and saving is retried, so
            // leaving the copy would add another one with every attempt.
            if let conflict {
                try? fileManager.removeItem(at: conflict)
            }
            throw error
        }
        let finalURL = rename(url, to: stem(for: body, at: url, previous: previous))

        var note = Note(url: finalURL, body: body, modifiedAt: Date(), openedAt: nil)
        let index = notes.firstIndex { $0.url == url }
        if let index {
            note.openedAt = notes[index].openedAt
            notes[index] = note
        } else {
            // Dropped by a reload while the file was missing; it exists again.
            notes.insert(note, at: 0)
        }
        if let conflict, let copy = loadNote(at: conflict) {
            notes.insert(copy, at: (index ?? 0) + 1)
        }
        return finalURL
    }

    /// Copies the file at `url` to a "(conflict)" sibling if it holds something
    /// that is neither what Noter last knew nor what it is about to write.
    /// Returns the copy, or nil when nothing would be lost.
    private func setAsideExternalVersion(at url: URL, known: String?, replacement: String) throws -> URL? {
        guard fileManager.fileExists(atPath: url.path) else { return nil }
        // Undecodable content can't be what Noter wrote, so it is kept too. The
        // copy is made from the file itself, and throws if that is unreadable.
        if let external = try? String(contentsOf: url, encoding: .utf8) {
            // The editor turns CRLF into LF, so that alone isn't an edit.
            let versions = [known, replacement].compactMap(\.self).map(Self.withUnixNewlines)
            if versions.contains(Self.withUnixNewlines(external)) {
                return nil
            }
        }
        let suffix = Slugify.conflictSuffix
        let stem = Slugify.truncated(
            url.deletingPathExtension().lastPathComponent,
            toFit: Slugify.maxStemLength - suffix.utf8.count
        )
        let copy = uniqueURL(in: folder, stem: stem + suffix)
        try fileManager.copyItem(at: url.resolvingSymlinksInPath(), to: copy)
        return copy
    }

    private static func withUnixNewlines(_ text: String) -> String {
        text.replacingOccurrences(of: "\r\n", with: "\n")
    }

    /// The file name, without extension, that a note with this body should have.
    private func stem(for body: String, at url: URL, previous: String?) -> String {
        let current = url.deletingPathExtension().lastPathComponent
        let title = Slugify.title(from: body)
        let hasText = body.contains { !$0.isWhitespace }
        if hasText, title.isEmpty {
            // Only frontmatter: Obsidian keeps such a note's title in its name.
            return current
        }
        // The marker is all that tells a conflict copy from the original, so it
        // stays while the user is merging and goes once they retitle the note.
        let isConflictCopy = Slugify.conflictMarker(in: current) != nil
        if isConflictCopy, let previous, Slugify.title(from: previous) == title {
            return current
        }
        return Slugify.filename(from: body)
    }

    /// Moves the note at `url` to `stem`, taking its pin along, and returns
    /// where it ended up.
    ///
    /// The body is already on disk by now, so a failed move only leaves an
    /// outdated name behind and the next save tries again. Writing the new file
    /// and then deleting the old one instead would lose the note on a case-only
    /// rename, where both names are the same file, and leave a second copy
    /// behind each time the delete failed.
    private func rename(_ url: URL, to stem: String) -> URL {
        guard stem != url.deletingPathExtension().lastPathComponent else { return url }
        let target = uniqueURL(in: folder, stem: stem, excluding: url)
        guard target.lastPathComponent != url.lastPathComponent else { return url }
        do {
            try fileManager.moveItem(at: url, to: target)
        } catch {
            NSLog("[Noter] could not rename \(url.lastPathComponent): \(error)")
            return url
        }
        if pinnedPaths.remove(url.path) != nil {
            pinnedPaths.insert(target.path)
            persistPins()
        }
        return target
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
            let dest = uniqueTrashURL(for: url)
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
            .compactMap(loadNote)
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
        let dest = uniqueURL(in: folder, stem: stem)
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

    /// Removes notes in `trashFolder` that were deleted longer than `trashTTL`
    /// ago. A note moved there in Finder or Obsidian keeps its old mtime, so the
    /// day it entered the folder counts too.
    /// Anything that isn't a markdown file wasn't put there by Noter and stays.
    /// Called on init and from `reload()` so it runs at every panel show.
    func purgeExpiredTrash(now: Date = Date()) {
        let cutoff = now.addingTimeInterval(-trashTTL)
        for item in markdownFiles(in: trashFolder) {
            let dates = try? item.resourceValues(forKeys: [.contentModificationDateKey, .addedToDirectoryDateKey])
            guard let mtime = dates?.contentModificationDate else { continue }
            guard max(mtime, dates?.addedToDirectoryDate ?? mtime) < cutoff else { continue }
            try? fileManager.removeItem(at: item)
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

    /// A path in `directory` that no other file uses, adding " 2", " 3", … to
    /// `stem` until one is free. `existing` is the file being renamed: finding
    /// that one is no collision, even under a name that differs only in case.
    private func uniqueURL(
        in directory: URL,
        stem: String,
        ext: String = "md",
        excluding existing: URL? = nil
    ) -> URL {
        var counter = 1
        while true {
            let suffix = (counter == 1 ? "" : " \(counter)") + ".\(ext)"
            // Names from outside Noter can be long enough that a counter overflows them.
            let fitted = Slugify.truncated(stem, toFit: Slugify.maxComponentLength - suffix.utf8.count)
            let candidate = directory.appendingPathComponent(fitted + suffix)
            let isTaken = fileManager.fileExists(atPath: candidate.path)
            let isExisting = existing.map { isSameItem(candidate, $0) } ?? false
            if !isTaken || isExisting {
                return candidate
            }
            counter += 1
        }
    }

    private func uniqueTrashURL(for url: URL) -> URL {
        uniqueURL(
            in: trashFolder,
            stem: url.deletingPathExtension().lastPathComponent,
            ext: url.pathExtension
        )
    }
}
