import Foundation
@testable import Noter
import Testing

@MainActor
struct AppViewModelTests {
    @Test
    func pinsGoToTheInjectedPreferences() throws {
        try withTempVault { folder, defaults in
            let app = try AppViewModel(defaults: defaults) { _ in folder }
            let note = try app.store.createNote(initialBody: "# A")
            app.store.togglePin(note.url)
            #expect(defaults.stringArray(forKey: SettingsKey.pinnedNotes) == [note.url.path])
        }
    }

    /// Picking another vault is how someone gets out of a vault that stopped
    /// accepting writes, which is exactly when there is unsaved text.
    @Test
    func switchingVaultsCarriesUnsavedTextAlong() throws {
        try withTempVault { folder, defaults in
            let next = folder.deletingLastPathComponent().appendingPathComponent("Next")
            var current = folder
            let app = try AppViewModel(defaults: defaults) { _ in current }
            try app.editor.open(app.store.createNote(initialBody: "# Note"))
            app.editor.body = "# Note\n\nunsaved"

            try withoutWriteAccess(to: folder) {
                current = next
                app.reloadVault()
            }

            #expect(app.store.folder == next)
            #expect(app.editor.body == "# Note\n\nunsaved")
            #expect(try read(next.appendingPathComponent("Note.md")) == "# Note\n\nunsaved")
        }
    }

    @Test
    func switchingVaultsStartsBlankWhenEverythingWasSaved() throws {
        try withTempVault { folder, defaults in
            let next = folder.deletingLastPathComponent().appendingPathComponent("Next")
            var current = folder
            let app = try AppViewModel(defaults: defaults) { _ in current }
            try app.editor.open(app.store.createNote(initialBody: "# Note"))
            app.editor.body = "# Note\n\nsaved on the way out"

            current = next
            app.reloadVault()

            #expect(app.editor.body.isEmpty)
            #expect(app.store.notes.isEmpty)
            #expect(try read(folder.appendingPathComponent("Note.md")) == "# Note\n\nsaved on the way out")
        }
    }
}
