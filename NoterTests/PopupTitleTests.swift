@testable import Noter
import Testing

struct PopupTitleTests {
    @Test
    func followsTheFirstLineBeingEdited() {
        let title = PopupTitle(body: "# Renamed\n\nbody", filename: "Old name")
        #expect(title.display == "Renamed")
    }

    @Test
    func fallsBackToTheFilenameThenToAPlaceholder() {
        #expect(PopupTitle(body: "\n  \n", filename: "Old name").display == "Old name")
        #expect(PopupTitle(body: "", filename: nil).display == "New note")
    }

    @Test
    func keepsTheMarkerOfAConflictCopy() {
        #expect(PopupTitle(body: "# Plan", filename: "Plan (conflict)").display == "Plan (conflict)")
        #expect(PopupTitle(body: "", filename: "Plan (conflict) 2").display == "Plan (conflict) 2")
        let long = PopupTitle(body: String(repeating: "a", count: 40), filename: "aaa (conflict)")
        #expect(long.display == String(repeating: "a", count: 17) + "… (conflict)")
    }

    @Test
    func shortensLongTitlesButKeepsTheFullText() {
        let long = String(repeating: "a", count: 31)
        let title = PopupTitle(body: long, filename: nil)
        #expect(title.display == String(repeating: "a", count: 28) + "…")
        #expect(title.full == long)
        #expect(title.isShortened)
        #expect(!PopupTitle(body: String(long.dropLast()), filename: nil).isShortened)
    }
}
