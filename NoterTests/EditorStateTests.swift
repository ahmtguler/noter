import Foundation
@testable import Noter
import Testing

/// Covers the save/rename/delete path, which had no tests despite owning every
/// write to the user's vault.
///
/// The autosave debounce is 500ms on the main queue, so a `body` assignment in
/// a synchronous test leaves a *pending, unpersisted* edit — exactly the window
/// the delete-ordering bug lived in. Tests rely on that rather than waiting.
@MainActor
struct EditorStateTests {
    // MARK: - Saving

    @Test
    func openLoadsBodyAndTracksTheNote() throws {
        try withTempVault { folder, defaults in
            let store = try NoteStore(folder: folder, defaults: defaults)
            let editor = EditorState(store: store)
            let note = try store.createNote(initialBody: "# Hello")

            editor.open(note)

            #expect(editor.body == "# Hello")
            #expect(editor.currentNote?.url == note.url)
        }
    }

    @Test
    func flushPersistsAPendingEdit() throws {
        try withTempVault { folder, defaults in
            let store = try NoteStore(folder: folder, defaults: defaults)
            let editor = EditorState(store: store)
            let note = try store.createNote(initialBody: "# Hello")
            editor.open(note)

            editor.body = "# Hello\n\nnew paragraph"
            editor.flush()

            let onDisk = try String(contentsOf: note.url, encoding: .utf8)
            #expect(onDisk.contains("new paragraph"))
        }
    }

    @Test
    func flushRenamesWhenTheFirstLineChanges() throws {
        try withTempVault { folder, defaults in
            let store = try NoteStore(folder: folder, defaults: defaults)
            let editor = EditorState(store: store)
            let note = try store.createNote(initialBody: "# Old title")
            editor.open(note)

            editor.body = "# New title"
            editor.flush()

            #expect(editor.currentNote?.url.lastPathComponent == "New title.md")
            #expect(!FileManager.default.fileExists(atPath: note.url.path))
        }
    }

    @Test
    func blankDraftWritesNothingUntilItHasContent() throws {
        try withTempVault { folder, defaults in
            let store = try NoteStore(folder: folder, defaults: defaults)
            let editor = EditorState(store: store)

            editor.startBlankDraft()
            editor.flush()

            #expect(editor.currentNote == nil)
            #expect(store.notes.isEmpty)
        }
    }

    @Test
    func draftBecomesARealNoteOnFirstNonEmptyFlush() throws {
        try withTempVault { folder, defaults in
            let store = try NoteStore(folder: folder, defaults: defaults)
            let editor = EditorState(store: store)
            editor.startBlankDraft()

            editor.body = "# Promoted"
            editor.flush()

            #expect(store.notes.count == 1)
            #expect(editor.currentNote?.url.lastPathComponent == "Promoted.md")
        }
    }

    // MARK: - Deleting

    /// Regression: deleting the open note within the autosave window used to
    /// resurrect it. `delete` ran first, then `open`/`startBlankDraft` flushed
    /// the still-pending body back to the deleted note's original path —
    /// recreating the file in the live vault, untracked by the store.
    @Test
    func deletingTheOpenNoteWithAPendingEditDoesNotResurrectIt() throws {
        try withTempVault { folder, defaults in
            let store = try NoteStore(folder: folder, defaults: defaults)
            let editor = EditorState(store: store)
            let note = try store.createNote(initialBody: "# Keep")
            editor.open(note)

            // Pending edit: same slug, so no rename — only a body change.
            editor.body = "# Keep\n\nedited just before deleting"
            try editor.delete(note)

            #expect(!FileManager.default.fileExists(atPath: note.url.path))
            #expect(store.notes.isEmpty)
        }
    }

    /// The flush that now precedes the delete can rename the file, which
    /// invalidates the URL the caller passed in. The delete has to follow it.
    @Test
    func deletingAfterATitleEditRemovesTheRenamedFile() throws {
        try withTempVault { folder, defaults in
            let store = try NoteStore(folder: folder, defaults: defaults)
            let editor = EditorState(store: store)
            let note = try store.createNote(initialBody: "# Old")
            editor.open(note)

            editor.body = "# Renamed before delete"
            try editor.delete(note)

            let renamed = folder.appendingPathComponent("Renamed before delete.md")
            #expect(!FileManager.default.fileExists(atPath: note.url.path))
            #expect(!FileManager.default.fileExists(atPath: renamed.path))
            #expect(store.notes.isEmpty)
        }
    }

    /// The delete is a soft delete, so the pending edit should survive in trash
    /// rather than being silently dropped.
    @Test
    func theTrashedCopyKeepsThePendingEdit() throws {
        try withTempVault { folder, defaults in
            let store = try NoteStore(folder: folder, defaults: defaults)
            let editor = EditorState(store: store)
            let note = try store.createNote(initialBody: "# Keep")
            editor.open(note)

            editor.body = "# Keep\n\nedited just before deleting"
            try editor.delete(note)

            let trashed = store.trashedNotes()
            #expect(trashed.count == 1)
            #expect(trashed.first?.body.contains("edited just before deleting") == true)
        }
    }

    @Test
    func deletingTheOpenNoteMovesToTheNextOne() throws {
        try withTempVault { folder, defaults in
            let store = try NoteStore(folder: folder, defaults: defaults)
            let editor = EditorState(store: store)
            let first = try store.createNote(initialBody: "# First")
            _ = try store.createNote(initialBody: "# Second")
            editor.open(first)

            try editor.delete(first)

            #expect(editor.currentNote != nil)
            #expect(editor.currentNote?.url != first.url)
            #expect(editor.body.contains("Second"))
        }
    }

    @Test
    func deletingTheLastNoteFallsBackToABlankDraft() throws {
        try withTempVault { folder, defaults in
            let store = try NoteStore(folder: folder, defaults: defaults)
            let editor = EditorState(store: store)
            let only = try store.createNote(initialBody: "# Only")
            editor.open(only)

            try editor.delete(only)

            #expect(editor.currentNote == nil)
            #expect(editor.body.isEmpty)
            #expect(store.notes.isEmpty)
        }
    }

    /// Deleting a note from the ⌘P list while a *different* note is open must
    /// not disturb the open one.
    @Test
    func deletingAnUnopenedNoteLeavesTheOpenNoteAlone() throws {
        try withTempVault { folder, defaults in
            let store = try NoteStore(folder: folder, defaults: defaults)
            let editor = EditorState(store: store)
            let open = try store.createNote(initialBody: "# Open")
            let other = try store.createNote(initialBody: "# Other")
            editor.open(open)

            try editor.delete(other)

            #expect(editor.currentNote?.url == open.url)
            #expect(editor.body == "# Open")
            #expect(FileManager.default.fileExists(atPath: open.url.path))
        }
    }

    /// A pending edit to the open note must still reach disk when some other
    /// note is the one being deleted.
    @Test
    func deletingAnUnopenedNotePersistsThePendingEdit() throws {
        try withTempVault { folder, defaults in
            let store = try NoteStore(folder: folder, defaults: defaults)
            let editor = EditorState(store: store)
            let open = try store.createNote(initialBody: "# Open")
            let other = try store.createNote(initialBody: "# Other")
            editor.open(open)

            editor.body = "# Open\n\nstill being typed"
            try editor.delete(other)

            let onDisk = try String(contentsOf: open.url, encoding: .utf8)
            #expect(onDisk.contains("still being typed"))
        }
    }

    // MARK: - Picking up external changes

    /// The vault is shared with Obsidian, so a note can change under the app.
    /// The store only loaded `notes` in `init`, so that edit stayed invisible
    /// and the next autosave overwrote it with Noter's stale copy.
    @Test
    func resyncAdoptsAnEditMadeOutsideTheApp() throws {
        try withTempVault { folder, defaults in
            let store = try NoteStore(folder: folder, defaults: defaults)
            let editor = EditorState(store: store)
            let note = try store.createNote(initialBody: "# Shared")
            editor.open(note)

            // Simulate Obsidian writing to the same file.
            try "# Shared\n\nedited in Obsidian".write(to: note.url, atomically: true, encoding: .utf8)
            try store.reload()
            editor.resyncWithStore()

            #expect(editor.body.contains("edited in Obsidian"))
        }
    }

    /// And the edit must survive the next save rather than being clobbered.
    @Test
    func anExternalEditIsNotOverwrittenByTheNextFlush() throws {
        try withTempVault { folder, defaults in
            let store = try NoteStore(folder: folder, defaults: defaults)
            let editor = EditorState(store: store)
            let note = try store.createNote(initialBody: "# Shared")
            editor.open(note)

            try "# Shared\n\nedited in Obsidian".write(to: note.url, atomically: true, encoding: .utf8)
            try store.reload()
            editor.resyncWithStore()
            editor.flush()

            let onDisk = try String(contentsOf: note.url, encoding: .utf8)
            #expect(onDisk.contains("edited in Obsidian"))
        }
    }

    @Test
    func resyncMovesOnWhenTheOpenNoteDisappearsExternally() throws {
        try withTempVault { folder, defaults in
            let store = try NoteStore(folder: folder, defaults: defaults)
            let editor = EditorState(store: store)
            let note = try store.createNote(initialBody: "# Gone")
            _ = try store.createNote(initialBody: "# Survivor")
            editor.open(note)

            try FileManager.default.removeItem(at: note.url)
            try store.reload()
            editor.resyncWithStore()

            #expect(editor.currentNote?.url != note.url)
            #expect(editor.body.contains("Survivor"))
        }
    }

    @Test
    func resyncLeavesAnUnchangedNoteAlone() throws {
        try withTempVault { folder, defaults in
            let store = try NoteStore(folder: folder, defaults: defaults)
            let editor = EditorState(store: store)
            let note = try store.createNote(initialBody: "# Stable")
            editor.open(note)

            try store.reload()
            editor.resyncWithStore()

            #expect(editor.currentNote?.url == note.url)
            #expect(editor.body == "# Stable")
        }
    }

    /// The switcher hands over the copy it listed, which predates the flush
    /// that opening performs. Adopting it put the old text back in the editor.
    @Test
    func reopeningTheOpenNoteKeepsThePendingEdit() throws {
        try withTempVault { folder, defaults in
            let store = try NoteStore(folder: folder, defaults: defaults)
            let editor = EditorState(store: store)
            let listed = try store.createNote(initialBody: "# Same")
            editor.open(listed)

            editor.body = "# Same but renamed\n\nmore"
            editor.open(listed)

            #expect(editor.body == "# Same but renamed\n\nmore")
            #expect(editor.currentNote?.url.lastPathComponent == "Same but renamed.md")
            #expect(store.notes.count == 1)
        }
    }

    /// Only the file name used to refresh the open note, so a title edit that
    /// doesn't change the name left the title bar showing the old one.
    @Test
    func theOpenNoteFollowsATitleEditThatKeepsTheFileName() throws {
        try withTempVault { folder, defaults in
            let store = try NoteStore(folder: folder, defaults: defaults)
            let editor = EditorState(store: store)
            try editor.open(store.createNote(initialBody: "# Ready"))

            editor.body = "# Ready?"
            editor.flush()

            #expect(editor.currentNote?.title == "Ready?")
        }
    }

    // MARK: - Conflicts

    @Test
    func anExternalEditDuringAPendingOneIsKept() throws {
        try withTempVault { folder, defaults in
            let store = try NoteStore(folder: folder, defaults: defaults)
            let editor = EditorState(store: store)
            let note = try store.createNote(initialBody: "# Shared")
            editor.open(note)

            editor.body = "# Shared\n\nours"
            try write("# Shared\n\nexternal", to: note.url)
            editor.flush()

            #expect(try read(note.url) == "# Shared\n\nours")
            #expect(try read(folder.appendingPathComponent("Shared (conflict).md")) == "# Shared\n\nexternal")
            #expect(editor.body == "# Shared\n\nours")

            // The conflict is settled; carrying on must not produce another.
            editor.body += " and more"
            editor.flush()
            #expect(store.notes.count == 2)
        }
    }

    /// A reload replaces the store's copy with the external version, so only
    /// the editor still knows what its pending edit was based on.
    @Test
    func aReloadDoesNotHideTheConflictOrDropThePendingEdit() throws {
        try withTempVault { folder, defaults in
            let store = try NoteStore(folder: folder, defaults: defaults)
            let editor = EditorState(store: store)
            let note = try store.createNote(initialBody: "# Shared")
            editor.open(note)

            editor.body = "# Shared\n\nours"
            try write("# Shared\n\nexternal", to: note.url)
            try store.reload()
            editor.resyncWithStore()
            #expect(editor.body == "# Shared\n\nours")

            editor.flush()

            #expect(try fileNames(in: folder) == ["Shared (conflict).md", "Shared.md"])
        }
    }

    // MARK: - Failed saves

    @Test
    func aFailedSaveIsReportedAndRetried() throws {
        try withTempVault { folder, defaults in
            let store = try NoteStore(folder: folder, defaults: defaults)
            let editor = EditorState(store: store)
            let note = try store.createNote(initialBody: "# Note")
            editor.open(note)
            #expect(editor.saveError == nil)

            editor.body = "# Note\n\nmore"
            try withoutWriteAccess(to: folder) {
                editor.flush()
                #expect(editor.saveError?.isEmpty == false)
                #expect(editor.hasUnsavedChanges)
            }
            #expect(try read(note.url) == "# Note")

            editor.flush()

            #expect(editor.saveError == nil)
            #expect(!editor.hasUnsavedChanges)
            #expect(try read(note.url) == "# Note\n\nmore")
        }
    }

    @Test
    func aDraftThatCannotBeSavedIsKept() throws {
        try withTempVault { folder, defaults in
            let store = try NoteStore(folder: folder, defaults: defaults)
            let editor = EditorState(store: store)

            editor.body = "# Draft"
            try withoutWriteAccess(to: folder) {
                editor.flush()
                #expect(editor.saveError != nil)
                #expect(store.notes.isEmpty)
            }
            editor.flush()

            #expect(editor.saveError == nil)
            #expect(store.notes.map(\.title) == ["Draft"])
        }
    }

    /// Leaving the note would replace the only copy of the text.
    @Test
    func anUnsavedNoteIsNotLeftBehind() throws {
        try withTempVault { folder, defaults in
            let store = try NoteStore(folder: folder, defaults: defaults)
            let editor = EditorState(store: store)
            let note = try store.createNote(initialBody: "# Note")
            let other = try store.createNote(initialBody: "# Other")
            editor.open(note)

            editor.body = "# Note\n\nunsaved"
            try withoutWriteAccess(to: folder) {
                editor.open(other)
                #expect(editor.body == "# Note\n\nunsaved")
                editor.startBlankDraft()
                #expect(editor.body == "# Note\n\nunsaved")
                #expect(editor.currentNote?.url == note.url)
            }

            editor.open(other)
            #expect(editor.currentNote?.url == other.url)
            #expect(try read(note.url) == "# Note\n\nunsaved")
        }
    }

    // MARK: - Duplicating

    @Test
    func duplicatingIncludesThePendingEditAndOpensTheCopy() throws {
        try withTempVault { folder, defaults in
            let store = try NoteStore(folder: folder, defaults: defaults)
            let editor = EditorState(store: store)
            try editor.open(store.createNote(initialBody: "# Plan"))

            editor.body = "# Plan\n\njust typed"
            let copy = try #require(try editor.duplicateCurrent())

            #expect(copy.body == "# Plan (copy)\n\njust typed")
            #expect(editor.currentNote?.url == copy.url)
            #expect(editor.body == copy.body)
            #expect(try fileNames(in: folder) == ["Plan (copy).md", "Plan.md"])
        }
    }

    @Test
    func duplicatingABlankDraftDoesNothing() throws {
        try withTempVault { folder, defaults in
            let store = try NoteStore(folder: folder, defaults: defaults)
            let editor = EditorState(store: store)
            #expect(try editor.duplicateCurrent() == nil)
            #expect(store.notes.isEmpty)
        }
    }

    @Test
    func duplicatingANoteThatCannotBeSavedThrows() throws {
        try withTempVault { folder, defaults in
            let store = try NoteStore(folder: folder, defaults: defaults)
            let editor = EditorState(store: store)
            try editor.open(store.createNote(initialBody: "# Plan"))
            editor.body = "# Plan\n\nunsaved"
            try withoutWriteAccess(to: folder) {
                #expect(throws: (any Error).self) { try editor.duplicateCurrent() }
                #expect(editor.body == "# Plan\n\nunsaved")
            }
        }
    }
}
