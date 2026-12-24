import SwiftUI

/// Row inside the ⌘K palette's "Recently Deleted" view. Shows the note's
/// title and how long ago it was trashed, with Restore + Delete-permanently
/// icon buttons on the right.
struct TrashRow: View {
    let note: Note
    let isSelected: Bool
    let onRestore: () -> Void
    let onPurge: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(note.title)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                Text("Deleted \(RelativeTime.string(from: note.modifiedAt))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            OverlayRowIconButton(
                systemName: "arrow.uturn.backward",
                tooltip: "Restore",
                tint: .accentColor,
                action: onRestore
            )
            OverlayRowIconButton(
                systemName: "trash",
                tooltip: "Delete permanently",
                tint: .red,
                action: onPurge
            )
        }
        .overlayRow(isSelected: isSelected)
    }
}
