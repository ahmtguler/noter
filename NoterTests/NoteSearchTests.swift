import Foundation
@testable import Noter
import Testing

struct NoteSearchTests {
    @Test(arguments: ["", "   ", "\t"])
    func aBlankQueryListsEverythingByRecency(query: String) {
        let notes = [
            note("Old", modified: 1),
            note("Reopened", modified: 0, opened: 9),
            note("New", modified: 5)
        ]
        #expect(titles(notes, query) == ["Reopened", "New", "Old"])
    }

    @Test
    func aTitleMatchBeatsANewerBodyMatch() {
        let notes = [
            note("Groceries", text: "ask about the plan", modified: 9),
            note("Plan", modified: 1)
        ]
        #expect(titles(notes, "plan") == ["Plan", "Groceries"])
    }

    /// Even a scattered title match outranks a literal hit in the body.
    @Test
    func aFuzzyTitleMatchBeatsABodyMatch() {
        let notes = [
            note("Other", text: "brpc", modified: 9),
            note("Blockchain RPC", modified: 1)
        ]
        #expect(titles(notes, "brpc") == ["Blockchain RPC", "Other"])
    }

    @Test
    func recencyBreaksTies() {
        let notes = [
            note("One", text: "needle", modified: 1),
            note("Two", text: "needle", modified: 3),
            note("Six", text: "needle", modified: 0, opened: 2)
        ]
        #expect(titles(notes, "needle") == ["Two", "Six", "One"])
    }

    @Test
    func pinnedNotesComeFirstButStillHaveToMatch() {
        let notes = [
            note("Plan A", modified: 3),
            note("Groceries", text: "plan", modified: 2),
            note("Unrelated", modified: 1)
        ]
        let pinned: Set = [notes[1].url, notes[2].url]
        let matches = NoteSearch.matches(in: notes, query: "plan") { pinned.contains($0) }
        #expect(matches.map(\.note.title) == ["Groceries", "Plan A"])
    }

    @Test
    func surroundingWhitespaceIsIgnored() {
        #expect(titles([note("Plan", modified: 1)], "  plan ") == ["Plan"])
    }

    // MARK: - Snippets

    @Test
    func titleHitsHaveNoSnippet() {
        let matches = NoteSearch.matches(in: [note("Plan", text: "plan", modified: 1)], query: "plan") { _ in false }
        #expect(matches.count == 1)
        #expect(matches.first?.snippet == nil)
    }

    @Test
    func aSnippetIsTheLineOfTheHit() {
        #expect(snippet("before\r\n- buy\t oat   MILK today\r\nafter", "milk") == "- buy oat MILK today")
    }

    @Test
    func aLongLineIsCutOnBothSidesOfTheHit() throws {
        let text = String(repeating: "x", count: 300) + " needle " + String(repeating: "y", count: 300)
        let result = try #require(snippet(text, "needle"))
        #expect(result.contains("needle"))
        #expect(result.hasPrefix("…x"))
        #expect(result.hasSuffix("y…"))
        #expect(result.count <= 92)
    }

    @Test
    func aHitAtTheEndOfTheBodyHasNoTrailingEllipsis() {
        #expect(snippet("the last word is needle", "needle") == "the last word is needle")
    }

    // MARK: - Helpers

    private func note(_ title: String, text: String = "", modified: Double, opened: Double? = nil) -> Note {
        Note(
            url: URL(fileURLWithPath: "/notes/\(title).md"),
            body: "# \(title)\n\n\(text)",
            modifiedAt: Date(timeIntervalSince1970: modified),
            openedAt: opened.map(Date.init(timeIntervalSince1970:))
        )
    }

    private func titles(_ notes: [Note], _ query: String) -> [String] {
        NoteSearch.matches(in: notes, query: query) { _ in false }.map(\.note.title)
    }

    private func snippet(_ text: String, _ query: String) -> String? {
        NoteSearch.matches(in: [note("Zzz", text: text, modified: 1)], query: query) { _ in false }.first?.snippet
    }
}
