@testable import MarkdownEditor
import Testing

struct DocumentSessionTests {
    private func session(loading text: String) -> DocumentSession {
        var session = DocumentSession()
        _ = session.load(text)
        return session
    }

    @Test
    func adoptsAnEditOfTheOpenDocument() {
        var session = session(loading: "a")
        #expect(session.receive("ab", generation: 1, hostText: "a") == .adopt)
        #expect(session.text == "ab")
        #expect(session.receive("abc", generation: 1, hostText: "ab") == .adopt)
    }

    /// Regression: a keystroke typed into note A that arrived after the switch
    /// to note B was written into B, and autosaved there.
    @Test
    func ignoresAnEditOfTheDocumentThatWasReplaced() {
        var session = session(loading: "note A")
        _ = session.load("note B")
        #expect(session.receive("note A!", generation: 1, hostText: "note B") == .ignore)
        #expect(session.text == "note B")
    }

    /// The same race one step earlier: the host has changed its text, but
    /// SwiftUI hasn't pushed it to the page yet, so the numbers still match.
    @Test
    func anEditLosesToHostTextThatIsNotLoadedYet() {
        var session = session(loading: "note A")
        #expect(session.receive("note A!", generation: 1, hostText: "note B") == .superseded)
        #expect(session.text == "note A")
        #expect(session.load("note B") != nil)
    }

    @Test
    func ignoresAnEchoOfTheLoadedText() {
        var session = session(loading: "a")
        #expect(session.receive("a", generation: 1, hostText: "a") == .ignore)
    }

    @Test
    func anUnnumberedEditCountsAsCurrent() {
        var session = session(loading: "a")
        #expect(session.receive("ab", generation: nil, hostText: "a") == .adopt)
    }

    @Test
    func loadsOnlyWhenTheTextDiffers() {
        var session = session(loading: "a")
        #expect(session.load("a") == nil)
        #expect(session.generation == 1)
        #expect(session.load("b") != nil)
        #expect(session.generation == 2)
    }

    /// Regression: clearing a note and starting a new one kept the first one's
    /// undo history, because both were empty.
    @Test
    func loadsAnotherDocumentWithEqualText() {
        var session = DocumentSession()
        #expect(session.load("", documentID: 1) != nil)
        #expect(session.load("", documentID: 1) == nil)
        #expect(session.load("", documentID: 2) != nil)
        #expect(!session.isCurrent(1))
    }

    /// A page that comes back after a content-process crash is empty and counts
    /// from 0, so the same text has to be sent again under a new number.
    @Test
    func aForcedReloadInvalidatesThePageBeforeIt() {
        var session = session(loading: "a")
        #expect(session.receive("ab", generation: 1, hostText: "a") == .adopt)
        #expect(session.load("ab", force: true) != nil)
        #expect(!session.isCurrent(0))
        #expect(!session.isCurrent(1))
        #expect(session.isCurrent(2))
    }

    /// Notes with CRLF endings are compared as the host holds them. The page
    /// reports nothing on load, so only a real edit converts the note.
    @Test
    func anEditOfACRLFNoteIsAdopted() {
        var session = session(loading: "one\r\ntwo")
        #expect(session.load("one\r\ntwo") == nil)
        #expect(session.receive("one\ntwo!", generation: 1, hostText: "one\r\ntwo") == .adopt)
    }
}
