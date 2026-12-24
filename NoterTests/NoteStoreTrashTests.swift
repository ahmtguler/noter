import Foundation
@testable import Noter
import Testing

@MainActor
struct NoteStoreTrashTests {
    /// Someone's own folder can share the legacy trash's name.
    @Test
    func migrationOnlyTakesMarkdownFiles() throws {
        try withTempVault { folder, defaults in
            let legacy = folder.deletingLastPathComponent().appendingPathComponent("Recently Deleted")
            let subfolder = legacy.appendingPathComponent("Archive.md")
            try FileManager.default.createDirectory(at: subfolder, withIntermediateDirectories: true)
            let photo = legacy.appendingPathComponent("photo.png")
            let note = legacy.appendingPathComponent("Old.md")
            try write("png", to: photo)
            try write("# Old", to: note)
            for url in [photo, note, subfolder] {
                try setModified(.distantPast, of: url)
            }

            let store = try NoteStore(folder: folder, defaults: defaults)

            #expect(FileManager.default.fileExists(atPath: photo.path))
            #expect(FileManager.default.fileExists(atPath: subfolder.path))
            #expect(!FileManager.default.fileExists(atPath: note.path))
            // Restamped: a long-dead note gets its 14 days from the migration.
            #expect(store.trashedNotes().map(\.title) == ["Old"])
        }
    }

    /// With the subfolder itself named "Recently Deleted", the legacy sibling
    /// path *is* the live folder.
    @Test
    func migrationLeavesALiveFolderOfTheSameNameAlone() throws {
        try withTempVault { root, defaults in
            let folder = root.appendingPathComponent("Recently Deleted")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try write("# Live", to: folder.appendingPathComponent("Live.md"))

            let store = try NoteStore(folder: folder, defaults: defaults)

            #expect(store.notes.map(\.title) == ["Live"])
            #expect(store.trashedNotes().isEmpty)
        }
    }

    @Test
    func purgeRemovesOnlyExpiredMarkdown() throws {
        try withTempVault { folder, defaults in
            let store = try NoteStore(folder: folder, defaults: defaults)
            let expired = store.trashFolder.appendingPathComponent("Expired.md")
            let recent = store.trashFolder.appendingPathComponent("Recent.md")
            let photo = store.trashFolder.appendingPathComponent("photo.png")
            for url in [expired, recent, photo] {
                try write("x", to: url)
            }
            let fifteenDaysAgo = Date().addingTimeInterval(-15 * 24 * 60 * 60)
            try setModified(fifteenDaysAgo, of: expired)
            try setModified(fifteenDaysAgo, of: photo)

            store.purgeExpiredTrash()

            #expect(!FileManager.default.fileExists(atPath: expired.path))
            #expect(FileManager.default.fileExists(atPath: recent.path))
            #expect(FileManager.default.fileExists(atPath: photo.path))
        }
    }

    @Test
    func trashedCountFollowsTheTrash() throws {
        try withTempVault { folder, defaults in
            let store = try NoteStore(folder: folder, defaults: defaults)
            #expect(store.trashedCount == 0)
            let note = try store.createNote(initialBody: "# A")
            try store.delete(note.url)
            try write("x", to: store.trashFolder.appendingPathComponent("photo.png"))
            #expect(store.trashedCount == 1)

            let trashed = try #require(store.trashedNotes().first)
            try store.restoreTrashed(trashed.url)

            #expect(store.trashedCount == 0)
        }
    }
}
