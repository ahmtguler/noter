import AppKit
import SwiftUI

/// ⌘P note switcher. Floats over the editor, lets the user fuzzy-search notes by
/// title and full-text-search note bodies, navigate with arrows, open with Enter.
struct SwitcherOverlay: View {
    @ObservedObject var store: NoteStore
    @ObservedObject var editor: EditorState
    @Binding var isShowing: Bool

    @State private var query = ""
    @State private var selection = RowSelection()

    var body: some View {
        // Searching reads every note's body, so do it once per render. The
        // handlers below search again instead, since what they act on may have
        // changed since the last render.
        let results = matches
        let ids = results.map(\.id)
        let selectedIndex = selection.index(in: ids)
        let selectedID = ids.isEmpty ? nil : ids[selectedIndex]
        return VStack(spacing: 0) {
            SearchField(
                text: $query,
                onMoveUp: moveSelection(by: -1),
                onMoveDown: moveSelection(by: 1),
                onCommit: commitSelection,
                onCancel: { isShowing = false }
            )
            .padding(.horizontal, 14)
            .frame(height: 38)

            Divider()

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        if store.notes.isEmpty {
                            OverlayEmptyState(systemName: "note.text", message: "No notes yet")
                        } else if results.isEmpty {
                            OverlayEmptyState(systemName: "magnifyingglass", message: "No matches")
                        }
                        ForEach(Array(results.enumerated()), id: \.element.id) { index, item in
                            Button {
                                selection.select(index, in: ids)
                                commitSelection()
                            } label: {
                                SwitcherRow(
                                    note: item.note,
                                    snippet: item.snippet,
                                    isSelected: index == selectedIndex,
                                    isCurrent: item.note.url == editor.currentNote?.url,
                                    isPinned: store.isPinned(item.note.url),
                                    onPin: { store.togglePin(item.note.url) },
                                    onDelete: { deleteNote(item.note) }
                                )
                            }
                            .buttonStyle(.plain)
                            .accessibilitySelected(index == selectedIndex)
                            // Use the note's URL as the scroll-target id —
                            // stable across reorders. .id(index) was tearing
                            // down rows on each pin toggle and the row state
                            // change wasn't visible until reopen.
                            .id(item.id)
                        }
                    }
                    // Top/bottom inset so the first/last row's selected or
                    // hover background doesn't butt against the divider above
                    // or the container's bottom edge — matches the command
                    // palette's list inset.
                    .padding(.vertical, 6)
                }
                .onChange(of: selectedID) { _, new in
                    if let new {
                        proxy.scrollTo(new, anchor: .center)
                    }
                }
            }
        }
        .frame(width: 380, height: 360)
        .overlayPanelChrome()
        .onAppear { selection.select(0, in: ids) }
        .onChange(of: query) { _, _ in selection.select(0, in: matches.map(\.id)) }
        // ⇧⌘⌫ deletes the highlighted row. PanelKeyMonitor intercepts the
        // chord before SearchField sees it, so it arrives as a notification.
        .onReceive(NotificationCenter.default.publisher(for: .noterDeleteActiveNote)) { _ in
            if let note = selectedNote {
                deleteNote(note)
            }
        }
    }

    private var matches: [NoteSearch.Match] {
        NoteSearch.matches(in: store.notes, query: query, isPinned: store.isPinned)
    }

    private var selectedNote: Note? {
        let results = matches
        guard !results.isEmpty else { return nil }
        return results[selection.index(in: results.map(\.id))].note
    }

    private func deleteNote(_ note: Note) {
        do {
            try editor.delete(note)
        } catch {
            NSLog("[Noter] delete failed: \(error)")
            return
        }
        moveSelection(by: 0)()
    }

    private func moveSelection(by delta: Int) -> () -> Void {
        {
            let ids = matches.map(\.id)
            selection.select(selection.index(in: ids) + delta, in: ids)
        }
    }

    private func commitSelection() {
        if let note = selectedNote {
            editor.open(note)
        }
        isShowing = false
    }
}

struct SwitcherRow: View {
    let note: Note
    /// Where the query was found in the body; nil when the title matched.
    let snippet: String?
    let isSelected: Bool
    let isCurrent: Bool
    let isPinned: Bool
    let onPin: () -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(note.title)
                        .font(.body.weight(.medium))
                        .lineLimit(1)
                    if isCurrent {
                        Text("Current")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(.thinMaterial, in: Capsule())
                    }
                }
                // The title alone doesn't explain a body hit, so show it.
                Text(snippet ?? details)
                    .foregroundStyle(.secondary)
                    .font(.caption)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            OverlayRowIconButton(
                systemName: isPinned ? "pin.fill" : "pin",
                tooltip: isPinned ? "Unpin" : "Pin",
                tint: isPinned ? .accentColor : nil,
                action: onPin
            )
            OverlayRowIconButton(
                systemName: "trash",
                tooltip: "Delete",
                action: onDelete
            )
        }
        .overlayRow(isSelected: isSelected)
    }

    private var details: String {
        "\(RelativeTime.string(from: note.modifiedAt)) · \(note.characterCount.formatted()) characters"
    }
}
