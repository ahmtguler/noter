import Foundation
@testable import Noter
import Testing

struct RowSelectionTests {
    private let rows = ["a", "b", "c", "d"].map { URL(fileURLWithPath: "/\($0).md") }

    @Test
    func followsTheItemWhenRowsMove() {
        var selection = RowSelection()
        selection.select(2, in: rows)
        #expect(selection.index(in: [rows[3], rows[2], rows[0], rows[1]]) == 1)
    }

    @Test
    func aRemovedItemLeavesTheRowThatTookItsPlace() {
        var selection = RowSelection()
        selection.select(1, in: rows)
        #expect(selection.index(in: [rows[0], rows[2], rows[3]]) == 1)
        selection.select(3, in: rows)
        #expect(selection.index(in: Array(rows.dropLast())) == 2)
    }

    @Test
    func staysWithinTheList() {
        var selection = RowSelection()
        selection.select(-1, in: rows)
        #expect(selection.index(in: rows) == 0)
        selection.select(9, in: rows)
        #expect(selection.index(in: rows) == 3)
        selection.select(1, in: [])
        #expect(selection.index(in: []) == 0)
    }
}
