import AppKit
import SwiftUI

/// ⌘P note switcher. Floats over the editor, lets the user fuzzy-search notes by
/// title and full-text-search note bodies, navigate with arrows, open with Enter.
struct SwitcherOverlay: View {
    @ObservedObject var store: NoteStore
    @ObservedObject var editor: EditorState
    @Binding var isShowing: Bool

    @State private var query = ""
    @State private var selectedIndex = 0

    var body: some View {
        // Searching reads every note's body, so do it once per render. The
        // handlers below search again instead, since what they act on may have
        // changed since the last render.
        let results = matches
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
                        ForEach(Array(results.enumerated()), id: \.element.note.id) { index, item in
                            Button {
                                selectedIndex = index
                                commitSelection()
                            } label: {
                                SwitcherRow(
                                    note: item.note,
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
                            .id(item.note.id)
                        }
                    }
                    // Top/bottom inset so the first/last row's selected or
                    // hover background doesn't butt against the divider above
                    // or the container's bottom edge — matches the command
                    // palette's list inset.
                    .padding(.vertical, 6)
                }
                .onChange(of: selectedIndex) { _, new in
                    if new < results.count {
                        proxy.scrollTo(results[new].note.id, anchor: .center)
                    }
                }
            }
        }
        .frame(width: 380, height: 360)
        .overlayPanelChrome()
        .onChange(of: query) { _, _ in selectedIndex = 0 }
        // ⇧⌘⌫ deletes the highlighted row. PanelKeyMonitor intercepts the
        // chord before SearchField sees it, so it arrives as a notification.
        .onReceive(NotificationCenter.default.publisher(for: .noterDeleteActiveNote)) { _ in
            let results = matches
            guard selectedIndex < results.count else { return }
            deleteNote(results[selectedIndex].note)
        }
    }

    private var matches: [(note: Note, score: Int)] {
        let raw: [(Note, Int)]
        if query.isEmpty {
            raw = store.notes
                .sorted { recencyKey($0) > recencyKey($1) }
                .map { ($0, 0) }
        } else {
            let trimmed = query.trimmingCharacters(in: .whitespaces)
            raw = store.notes
                .compactMap { note -> (Note, Int)? in
                    if let titleScore = FuzzyMatcher.score(query: trimmed, in: note.title) {
                        return (note, titleScore + 1000)
                    }
                    if note.body.localizedCaseInsensitiveContains(trimmed) {
                        return (note, 100)
                    }
                    return nil
                }
                .sorted { lhs, rhs in
                    if lhs.1 != rhs.1 {
                        return lhs.1 > rhs.1
                    }
                    return recencyKey(lhs.0) > recencyKey(rhs.0)
                }
        }
        // Pinned notes float to the top, preserving the relative ordering
        // produced above within each group.
        let pinned = raw.filter { store.isPinned($0.0.url) }
        let rest = raw.filter { !store.isPinned($0.0.url) }
        return pinned + rest
    }

    private func deleteNote(_ note: Note) {
        do {
            try editor.delete(note)
        } catch {
            NSLog("[Noter] delete failed: \(error)")
            return
        }
        selectedIndex = min(selectedIndex, max(0, matches.count - 1))
    }

    private func recencyKey(_ note: Note) -> Date {
        note.openedAt ?? note.modifiedAt
    }

    private func moveSelection(by delta: Int) -> () -> Void {
        {
            let lastIndex = matches.count - 1
            guard lastIndex >= 0 else { return }
            selectedIndex = max(0, min(lastIndex, selectedIndex + delta))
        }
    }

    private func commitSelection() {
        let results = matches
        guard selectedIndex < results.count else {
            isShowing = false
            return
        }
        let note = results[selectedIndex].note
        editor.open(note)
        isShowing = false
    }
}

struct SwitcherRow: View {
    let note: Note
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
                HStack(spacing: 6) {
                    Text(RelativeTime.string(from: note.modifiedAt))
                        .foregroundStyle(.secondary)
                        .font(.caption)
                    Text("·")
                        .foregroundStyle(.secondary)
                        .font(.caption)
                    Text("\(note.characterCount.formatted()) characters")
                        .foregroundStyle(.secondary)
                        .font(.caption)
                }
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
}
