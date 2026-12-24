import Combine
import Foundation

/// Owns the live `NoteStore` and `EditorState`, and can swap them when the user
/// changes the vault folder in Preferences. Views observe this object and
/// reactively re-render when the underlying store changes.
@MainActor
final class AppViewModel: ObservableObject {
    @Published var store: NoteStore
    @Published var editor: EditorState

    private let defaults: UserDefaults
    private let resolveFolder: (UserDefaults) throws -> URL

    /// `resolveFolder` is replaceable so tests can stay out of the user's vault.
    init(
        defaults: UserDefaults = .standard,
        resolveFolder: @escaping (UserDefaults) throws -> URL = { try Vault.notesFolder(defaults: $0) }
    ) throws {
        self.defaults = defaults
        self.resolveFolder = resolveFolder
        let store = try NoteStore(folder: resolveFolder(defaults), defaults: defaults)
        self.store = store
        editor = EditorState(store: store)
    }

    /// Picks up changes made to the vault outside Noter.
    ///
    /// `NoteStore.notes` was only ever populated in `init` and maintained
    /// purely in memory afterwards — there is no file-system watcher. For an
    /// app whose whole point is sharing an Obsidian vault, that meant a note
    /// edited in Obsidian while Noter ran stayed invisible for the rest of the
    /// session, and the next in-app save silently overwrote it with Noter's
    /// stale copy. Called when the popup is about to appear, which is the
    /// cheapest moment that reliably precedes the user reading or editing.
    func refreshFromDisk() {
        // Flush first so the editor's pending edits are on disk before the
        // reload reads it back; otherwise resync would treat them as an
        // external change and discard them.
        editor.flush()
        do {
            try store.reload()
        } catch {
            NSLog("[Noter] vault refresh failed: \(error)")
            return
        }
        editor.resyncWithStore()
    }

    /// Re-resolves the vault folder and rebuilds store + editor. Called after the
    /// user picks a new vault path or changes the subfolder in Preferences.
    ///
    /// Text the old vault wouldn't take becomes a new note in the new one. A
    /// folder that stopped accepting writes is a likely reason to switch.
    ///
    /// Returns false, with the old vault still open, if the new one can't be used.
    @discardableResult
    func reloadVault() -> Bool {
        let unsaved = editor.flush() ? nil : editor.body
        do {
            let newStore = try NoteStore(folder: resolveFolder(defaults), defaults: defaults)
            let newEditor = EditorState(store: newStore)
            if let unsaved {
                newEditor.body = unsaved
                newEditor.flush()
            }
            store = newStore
            editor = newEditor
            return true
        } catch {
            NSLog("[Noter] failed to reload vault: \(error)")
            return false
        }
    }
}
