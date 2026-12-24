import Foundation
@testable import Noter
import Testing

@MainActor
struct NoteStoreRenameTests {
    @Test
    func editingANoteWithFrontmatterKeepsItsName() throws {
        try withTempVault { folder, defaults in
            let url = folder.appendingPathComponent("Plan.md")
            try write("---\ntags: x\n---\n# Plan", to: url)
            let store = try NoteStore(folder: folder, defaults: defaults)
            let note = try #require(store.notes.first)
            #expect(note.title == "Plan")

            try store.save("---\ntags: x\n---\n# Plan\n\nmore", at: note.url)

            #expect(try fileNames(in: folder) == ["Plan.md"])
        }
    }

    /// Obsidian keeps the title in the file name, so a note can consist of
    /// properties alone. There is nothing to derive a better name from.
    @Test
    func aNoteWithOnlyFrontmatterKeepsItsName() throws {
        try withTempVault { folder, defaults in
            try write("---\ntags: x\n---\n", to: folder.appendingPathComponent("Meeting.md"))
            let store = try NoteStore(folder: folder, defaults: defaults)
            let note = try #require(store.notes.first)

            try store.save("---\ntags: y\n---\n", at: note.url)

            #expect(try fileNames(in: folder) == ["Meeting.md"])
        }
    }

    @Test
    func aDotTitleStaysListedAfterReload() throws {
        try withTempVault { folder, defaults in
            let store = try NoteStore(folder: folder, defaults: defaults)
            try store.createNote(initialBody: ".env notes")
            try store.reload()
            #expect(store.notes.map(\.title) == [".env notes"])
        }
    }

    @Test
    func aTitleOfLongEmojiCanBeSaved() throws {
        try withTempVault { folder, defaults in
            let store = try NoteStore(folder: folder, defaults: defaults)
            let body = String(repeating: "👨‍👩‍👧‍👦", count: 80)
            let first = try store.createNote(initialBody: body)
            let second = try store.createNote(initialBody: body)
            #expect(first.url != second.url)
            try store.reload()
            #expect(store.notes.count == 2)
        }
    }

    @Test
    func caseOnlyTitleChangeRenamesInPlace() throws {
        try withTempVault { folder, defaults in
            let store = try NoteStore(folder: folder, defaults: defaults)
            let note = try store.createNote(initialBody: "# hello")
            store.togglePin(note.url)

            let renamed = try store.save("# Hello", at: note.url)

            #expect(try fileNames(in: folder) == ["Hello.md"])
            #expect(try read(renamed) == "# Hello")
            #expect(store.notes.map(\.url) == [renamed])
            #expect(store.isPinned(renamed))
            #expect(!store.isPinned(note.url))
        }
    }

    @Test
    func renamingKeepsThePinAcrossLaunches() throws {
        try withTempVault { folder, defaults in
            let store = try NoteStore(folder: folder, defaults: defaults)
            let note = try store.createNote(initialBody: "# Old")
            store.togglePin(note.url)

            let renamed = try store.save("# New", at: note.url)

            let relaunched = try NoteStore(folder: folder, defaults: defaults)
            #expect(relaunched.isPinned(renamed))
            #expect(!relaunched.isPinned(note.url))
        }
    }
}
