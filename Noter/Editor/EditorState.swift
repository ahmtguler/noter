import Combine
import Foundation

/// Drives the editor view: holds the body being edited, the URL it belongs to,
/// and debounces saves so disk writes are coalesced ~500ms after the last edit.
///
/// `body` always belongs to `currentNote`: switching notes saves it first, and
/// doesn't happen if that save fails.
///
/// Supports a "draft" mode (currentNote is nil) where the editor shows a blank
/// canvas without writing anything to disk. The first non-empty save promotes
/// the draft to a real note in the store.
@MainActor
final class EditorState: ObservableObject {
    @Published var body: String = ""
    @Published private(set) var currentNote: Note?
    /// Why the current text isn't on disk, short enough for the title bar.
    /// Nil once a later save gets through.
    @Published private(set) var saveError: String?

    /// Changes whenever the editor moves to another note or draft, but not when
    /// saving names a draft or renames a note.
    private(set) var documentID = UUID()

    private let store: NoteStore
    private var cancellables = Set<AnyCancellable>()
    /// What Noter last loaded from or saved to the open note's file; nil for a draft.
    private var persistedBody: String?

    init(store: NoteStore) {
        self.store = store
        observeChanges()
    }

    /// Whether the text in the editor has yet to reach the disk.
    var hasUnsavedChanges: Bool {
        guard currentNote != nil else { return !body.isEmpty }
        return persistedBody != body
    }

    /// Saves the current note and switches to `note`. Stays put if the save
    /// fails: the editor holds the only copy of that text.
    func open(_ note: Note) {
        let isAlreadyOpen = currentNote?.url == note.url
        guard flush() else { return }
        if isAlreadyOpen {
            // `note` is the caller's copy from before the flush, which may have
            // just saved newer text or renamed the file.
            if let current = currentNote {
                store.markOpened(current.url)
            }
            return
        }
        adopt(note)
    }

    /// Switch to a blank in-memory draft. Nothing is written to disk until the
    /// user types something and the autosave debounce fires. Like `open`, does
    /// nothing if the current note can't be saved.
    func startBlankDraft() {
        guard flush() else { return }
        adopt(nil)
    }

    /// Copies the open note, including anything typed since the last autosave,
    /// and opens the copy. Returns nil if there is no note to copy.
    @discardableResult
    func duplicateCurrent() throws -> Note? {
        try persistPendingEdits()
        guard let url = currentNote?.url else { return nil }
        let copy = try store.duplicate(url)
        adopt(copy)
        return copy
    }

    /// Deletes `note`, then moves the editor on if it was the open one.
    ///
    /// Order is the whole point. Callers used to delete first and switch notes
    /// afterwards, but `open`/`startBlankDraft` flush on entry, so that flush
    /// persisted the in-flight body back to the deleted note's original path.
    /// The file reappeared in the live vault, untracked by the store — invisible
    /// for the rest of the session, then listed again on the next launch as if
    /// the delete never happened.
    ///
    /// Throws without deleting when the open note has text that can't be saved,
    /// since the trash would only get the version before it.
    ///
    /// Returns the note the editor moved to, or nil if it fell back to a draft.
    @discardableResult
    func delete(_ note: Note) throws -> Note? {
        let wasOpen = currentNote?.url == note.url
        if wasOpen {
            try persistPendingEdits()
        } else {
            flush()
        }
        // Flushing can rename the open note, which invalidates the URL the
        // caller handed us, so re-resolve the target after persisting.
        let target = wasOpen ? (currentNote?.url ?? note.url) : note.url
        try store.delete(target)
        guard wasOpen else { return currentNote }
        adopt(store.notes.first)
        return currentNote
    }

    /// Re-points the editor at the store's copy of the open note after the
    /// store has been reloaded from disk.
    ///
    /// Callers flush before reloading, so the editor's own edits are already on
    /// disk by this point and anything that still differs came from outside
    /// Noter — Obsidian, or a sync client. That version wins, otherwise the
    /// next autosave would overwrite it with Noter's stale in-memory copy.
    ///
    /// Unless that flush failed. The editor then still holds text that exists
    /// nowhere else, so it stays, and the next save sorts out the conflict.
    func resyncWithStore() {
        guard !hasUnsavedChanges else { return }
        guard let current = currentNote else { return }
        guard let fresh = store.notes.first(where: { $0.url == current.url }) else {
            // The open note was deleted or moved outside Noter.
            adopt(store.notes.first)
            return
        }
        guard fresh.body != body else {
            // Same content; just refresh the metadata.
            currentNote = fresh
            return
        }
        adopt(fresh)
    }

    /// Points the editor at `note`, or at a blank draft when nil, *without*
    /// flushing. `open` and `startBlankDraft` flush before calling this;
    /// `delete` must not, because the note being left no longer exists.
    private func adopt(_ note: Note?) {
        // Before the published properties, so a redraw sees both change at once.
        documentID = UUID()
        currentNote = note
        body = note?.body ?? ""
        persistedBody = note?.body
        clearSaveError()
        if let note {
            store.markOpened(note.url)
        }
    }

    /// Persist any pending edits synchronously. Call when switching notes,
    /// hiding the panel, or terminating the app. Returns false if they could
    /// not be saved, in which case they stay pending and `saveError` says why.
    @discardableResult
    func flush() -> Bool {
        do {
            try persistPendingEdits()
            return true
        } catch {
            return false
        }
    }

    private func observeChanges() {
        $body
            .dropFirst()
            .debounce(for: .milliseconds(500), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.flush()
            }
            .store(in: &cancellables)
    }

    private func persistPendingEdits() throws {
        if hasUnsavedChanges {
            do {
                try persist(body)
            } catch {
                NSLog("[Noter] autosave failed: \(error)")
                saveError = Self.message(for: error)
                throw error
            }
        }
        clearSaveError()
    }

    /// Writes `body` to the open note, or to a new one when there is only a
    /// draft. Throws with nothing recorded as persisted, so the next flush
    /// tries again.
    private func persist(_ body: String) throws {
        guard let note = currentNote else {
            let created = try store.createNote(initialBody: body)
            currentNote = created
            persistedBody = body
            return
        }
        let url = try store.save(body, at: note.url, replacing: persistedBody)
        persistedBody = body
        // Also when the URL is unchanged: the title shown for the note comes
        // from its body, and not every title edit changes the file name.
        currentNote = store.notes.first { $0.url == url }
    }

    /// Assigning a `@Published` property redraws its observers even when the
    /// value is the same, and this runs on every autosave.
    private func clearSaveError() {
        if saveError != nil {
            saveError = nil
        }
    }

    private static func message(for error: Error) -> String {
        switch (error as? CocoaError)?.code {
        case .fileWriteOutOfSpace:
            "Not saved: the disk is full"
        case .fileWriteNoPermission, .fileReadNoPermission, .fileWriteVolumeReadOnly:
            "Not saved: no permission to write to the notes folder"
        case .fileNoSuchFile, .fileReadNoSuchFile:
            "Not saved: the notes folder is missing"
        default:
            "Not saved: the note could not be written"
        }
    }
}
