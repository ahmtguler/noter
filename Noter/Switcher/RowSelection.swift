import Foundation

/// The highlighted row of a list that can reorder while it is on screen.
///
/// Follows the item rather than its position: pinning a note or an edit from
/// Obsidian moves rows, and Enter or ⇧⌘⌫ would then hit a different note than
/// the one highlighted. The position is kept for when the item goes away.
struct RowSelection: Equatable {
    private var id: URL?
    private var index = 0

    /// Where the selection is in `ids` now; past the end only if that is empty.
    func index(in ids: [URL]) -> Int {
        if let id, let current = ids.firstIndex(of: id) {
            return current
        }
        return min(index, max(0, ids.count - 1))
    }

    /// Selects the row at `newIndex`, or the nearest one there is.
    mutating func select(_ newIndex: Int, in ids: [URL]) {
        index = max(0, min(newIndex, ids.count - 1))
        id = ids.isEmpty ? nil : ids[index]
    }
}
