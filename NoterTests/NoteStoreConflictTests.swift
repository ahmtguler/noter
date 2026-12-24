import Foundation
@testable import Noter
import Testing

@MainActor
struct NoteStoreConflictTests {
    @Test
    func savingOverAnExternalEditKeepsItAsASibling() throws {
        try withTempVault { folder, defaults in
            let store = try NoteStore(folder: folder, defaults: defaults)
            let note = try store.createNote(initialBody: "# Shared")
            try write("# Shared\n\nfrom Obsidian", to: note.url)

            let saved = try store.save("# Shared\n\nfrom Noter", at: note.url)

            #expect(saved == note.url)
            #expect(try fileNames(in: folder) == ["Shared (conflict).md", "Shared.md"])
            #expect(try read(saved) == "# Shared\n\nfrom Noter")
            let copy = folder.appendingPathComponent("Shared (conflict).md")
            #expect(try read(copy) == "# Shared\n\nfrom Obsidian")
            // Both derive "Shared" from the body, so the list needs the marker.
            #expect(store.notes.map(\.title) == ["Shared", "Shared (conflict)"])
        }
    }

    @Test
    func aSecondConflictDoesNotOverwriteTheFirst() throws {
        try withTempVault { folder, defaults in
            let store = try NoteStore(folder: folder, defaults: defaults)
            let note = try store.createNote(initialBody: "# Shared")
            for round in 1 ... 2 {
                try write("# Shared\n\nexternal \(round)", to: note.url)
                try store.save("# Shared\n\nours \(round)", at: note.url)
            }

            let first = folder.appendingPathComponent("Shared (conflict).md")
            let second = folder.appendingPathComponent("Shared (conflict) 2.md")
            #expect(try read(first) == "# Shared\n\nexternal 1")
            #expect(try read(second) == "# Shared\n\nexternal 2")
            #expect(store.notes.count == 3)
        }
    }

    @Test
    func aConflictWhileRenamingKeepsBothVersions() throws {
        try withTempVault { folder, defaults in
            let store = try NoteStore(folder: folder, defaults: defaults)
            let note = try store.createNote(initialBody: "# Old")
            try write("# Old\n\nexternal", to: note.url)

            try store.save("# New", at: note.url)

            #expect(try fileNames(in: folder) == ["New.md", "Old (conflict).md"])
        }
    }

    /// Losing the marker on the first keystroke would leave two notes with the
    /// same title and no way to tell which one was the conflict.
    @Test
    func editingAConflictCopyKeepsItsNameUntilTheTitleChanges() throws {
        try withTempVault { folder, defaults in
            let copy = folder.appendingPathComponent("Shared (conflict).md")
            try write("# Shared", to: copy)
            let store = try NoteStore(folder: folder, defaults: defaults)
            let note = try #require(store.notes.first)

            let edited = try store.save("# Shared\n\nmerged", at: note.url)
            #expect(edited.lastPathComponent == "Shared (conflict).md")

            let retitled = try store.save("# Settled\n\nmerged", at: edited)
            #expect(retitled.lastPathComponent == "Settled.md")
        }
    }

    /// Bytes that aren't UTF-8 can't be compared or listed, but they are still
    /// someone's data.
    @Test
    func anUndecodableExternalVersionIsKeptByteForByte() throws {
        try withTempVault { folder, defaults in
            let store = try NoteStore(folder: folder, defaults: defaults)
            let note = try store.createNote(initialBody: "# Shared")
            let bytes = Data([0xFF, 0xFE, 0x41, 0x00])
            try bytes.write(to: note.url)

            try store.save("# Shared\n\nours", at: note.url)

            let copy = folder.appendingPathComponent("Shared (conflict).md")
            #expect(try Data(contentsOf: copy) == bytes)
        }
    }

    @Test(arguments: [
        ("nothing external changed", "# T\na", "# T\na", "# T\nb"),
        ("both sides made the same edit", "# T\na", "# T\nb", "# T\nb"),
        ("only line endings differ from the last save", "# T\na", "# T\r\na", "# T\nb"),
        ("only line endings differ from the new body", "# T\na", "# T\r\nb", "# T\nb")
    ])
    func noConflictCopy(when _: String, known: String, onDisk: String, ours: String) throws {
        try withTempVault { folder, defaults in
            let store = try NoteStore(folder: folder, defaults: defaults)
            let note = try store.createNote(initialBody: known)
            try write(onDisk, to: note.url)

            try store.save(ours, at: note.url)

            #expect(try fileNames(in: folder) == ["T.md"])
            #expect(try read(note.url) == ours)
        }
    }

    @Test
    func savingAfterTheFileVanishedRecreatesItWithoutAConflict() throws {
        try withTempVault { folder, defaults in
            let store = try NoteStore(folder: folder, defaults: defaults)
            let note = try store.createNote(initialBody: "# Gone")
            try FileManager.default.removeItem(at: note.url)
            // The reload drops it from the list; saving has to bring it back,
            // or the file exists but stays invisible until the next reload.
            try store.reload()

            try store.save("# Gone\n\nstill typing", at: note.url)

            #expect(try fileNames(in: folder) == ["Gone.md"])
            #expect(store.notes.map(\.url) == [note.url])
        }
    }

    /// Saving is retried on every keystroke, so a save that can't finish must
    /// not leave a copy behind each time.
    @Test
    func aFailedSaveLeavesNoConflictCopy() throws {
        try withTempVault { folder, defaults in
            let store = try NoteStore(folder: folder, fileManager: LockingFileManager(), defaults: defaults)
            let note = try store.createNote(initialBody: "# Shared")
            try write("# Shared\n\nexternal", to: note.url)
            defer {
                try? FileManager.default.setAttributes([.immutable: false], ofItemAtPath: note.url.path)
            }

            #expect(throws: (any Error).self) {
                try store.save("# Shared\n\nours", at: note.url)
            }

            #expect(try fileNames(in: folder) == ["Shared.md"])
            #expect(try read(note.url) == "# Shared\n\nexternal")
        }
    }
}

/// Locks each file it copies from, so the copy succeeds but replacing the
/// original afterwards doesn't.
private final class LockingFileManager: FileManager, @unchecked Sendable {
    override func copyItem(at source: URL, to destination: URL) throws {
        try super.copyItem(at: source, to: destination)
        try setAttributes([.immutable: true], ofItemAtPath: source.path)
    }
}
