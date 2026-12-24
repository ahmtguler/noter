/// Decides which document an edit coming back from the web view belongs to.
///
/// Swift and CodeMirror talk asynchronously, so when the host switches notes
/// there is a window in which a keystroke typed into the old one is still on
/// its way. Taken at face value, it would replace the new note's body with the
/// old note's text and be autosaved there.
///
/// Each load therefore gets a number, which the page echoes back with
/// everything it reports about the document. Kept free of WebKit and SwiftUI so
/// the rule can be tested on its own.
struct DocumentSession {
    enum Verdict: Equatable {
        /// A genuine edit of the open document.
        case adopt
        /// Belongs to a document that has been replaced, or changes nothing.
        case ignore
        /// The host has already moved on to other text that hasn't been pushed
        /// yet. The edit is void and the host's text should be loaded.
        case superseded
    }

    /// Identifies the last document sent to the page. 0 means none yet, which
    /// is also what a freshly loaded page reports until it is given one.
    private(set) var generation = 0

    /// The text both sides last agreed on.
    private(set) var text: String?

    /// The host's identity for the document the page holds.
    private var documentID: AnyHashable?

    /// Returns the message that loads `newText`, or nil when it is already
    /// what the editor holds. Pass `force` for a page that starts out empty.
    ///
    /// Equal text under a different `documentID` is still loaded: skipping it
    /// left the previous document's undo history in place, so ⌘Z brought its
    /// text into the new one.
    mutating func load(
        _ newText: String,
        documentID newID: AnyHashable? = nil,
        force: Bool = false
    ) -> OutboundMessage? {
        if !force, text == newText, documentID == newID {
            return nil
        }
        documentID = newID
        text = newText
        generation += 1
        return .setText(newText, generation: generation)
    }

    /// A message without a number is taken as current: losing every edit would
    /// be worse than the race this guards against.
    func isCurrent(_ messageGeneration: Int?) -> Bool {
        messageGeneration.map { $0 == generation } ?? true
    }

    /// Judges an edit reported by the page. `hostText` is what the host's
    /// binding holds right now.
    mutating func receive(_ edited: String, generation: Int?, hostText: String) -> Verdict {
        guard isCurrent(generation), edited != text else { return .ignore }
        guard hostText == text else { return .superseded }
        text = edited
        return .adopt
    }
}
