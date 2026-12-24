import Foundation
@testable import Noter
import Testing

/// Which note, and which file, the editor takes the open text to belong to.
@MainActor
struct EditorStateIdentityTests {
    /// Regression: "a;b.md" is listed as "a%3Bb.md", so the open note looked
    /// deleted and the editor moved to another one.
    @Test(arguments: [("Notes", "Buy milk; call Bob"), ("a;b", "hello")])
    func aRefreshStaysOnANoteWithASemicolonInItsPath(subfolder: String, title: String) throws {
        try withTempVault { root, defaults in
            let folder = root.appendingPathComponent(subfolder)
            let store = try NoteStore(folder: folder, defaults: defaults)
            let editor = EditorState(store: store)
            editor.body = title
            editor.flush()
            let other = folder.appendingPathComponent("zz.md")
            try write("zz", to: other)
            try setModified(Date().addingTimeInterval(60), of: other)

            try store.reload()
            editor.resyncWithStore()

            #expect(editor.body == title)
        }
    }

    @Test
    func savingThroughASymlinkUpdatesTheRealFile() throws {
        try withTempVault { folder, defaults in
            let target = folder.deletingLastPathComponent().appendingPathComponent("real.md")
            let link = folder.appendingPathComponent("Linked.md")
            try write("Linked", to: target)
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
            let store = try NoteStore(folder: folder, defaults: defaults)
            let editor = EditorState(store: store)
            try editor.open(#require(store.notes.first))
            try write("Linked\ntheirs", to: target)

            editor.body = "Linked\nmine"
            editor.flush()

            #expect(try read(target) == "Linked\nmine")
            #expect(try FileManager.default.destinationOfSymbolicLink(atPath: link.path) == target.path)
            #expect(try read(folder.appendingPathComponent("Linked (conflict).md")) == "Linked\ntheirs")
        }
    }

    @Test
    func anUnsavableNoteIsNotDeleted() throws {
        try withTempVault { folder, defaults in
            let store = try NoteStore(folder: folder, defaults: defaults)
            let editor = EditorState(store: store)
            let note = try store.createNote(initialBody: "note")
            editor.open(note)
            editor.body = "note\nunsaved"

            try withoutWriteAccess(to: folder) {
                #expect(throws: (any Error).self) { try editor.delete(note) }
            }

            #expect(editor.body == "note\nunsaved")
            #expect(store.trashedCount == 0)
        }
    }

    /// The editor drops its undo history when this changes, so it must on a
    /// switch between equal notes and must not when a draft gets its file.
    @Test
    func documentIDFollowsTheNoteNotItsFile() throws {
        try withTempVault { folder, defaults in
            let store = try NoteStore(folder: folder, defaults: defaults)
            let editor = EditorState(store: store)
            let draft = editor.documentID
            editor.body = "First"
            editor.flush()
            editor.body = "Renamed"
            editor.flush()
            #expect(editor.documentID == draft)

            editor.body = ""
            editor.startBlankDraft()
            #expect(editor.documentID != draft)
        }
    }
}
