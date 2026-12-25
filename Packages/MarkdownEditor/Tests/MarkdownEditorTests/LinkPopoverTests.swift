@testable import MarkdownEditor
import SwiftUI
import Testing

@MainActor
struct LinkPopoverTests {
    /// Regression: the popover stayed open across a note switch with the old
    /// note's offsets, so confirming it rewrote an arbitrary range of the new
    /// one.
    @Test
    func loadingAnotherNoteClosesThePopover() async {
        let linkState = LinkPopoverState()
        let coordinator = EditorWebView.Coordinator(
            text: .constant("[a](https://a.com)"),
            configuration: .default,
            onCommandsReady: nil,
            onOpenURL: nil,
            linkState: linkState
        )
        coordinator.update(text: "[a](https://a.com)", documentID: nil, configuration: .default)
        linkState.presentInspect(LinkInspectPayload(
            url: "https://a.com",
            from: 0,
            to: 18,
            rect: ViewportRect(x: 0, y: 0, width: 10, height: 10)
        ))

        coordinator.update(text: "[a](https://a.com)", documentID: nil, configuration: .default)
        await Task.yield()
        #expect(linkState.active != nil)

        coordinator.update(text: "another note", documentID: nil, configuration: .default)
        await Task.yield()
        #expect(linkState.active == nil)
    }

    @Test
    func onlyTheUserClosingItReturnsFocusToTheEditor() {
        let linkState = LinkPopoverState()
        var focusCount = 0
        linkState.onReturnFocus = { focusCount += 1 }
        func present() {
            linkState.presentEdit(
                initialURL: "",
                range: 0 ... 4,
                rect: ViewportRect(x: 0, y: 0, width: 10, height: 10),
                kind: .createNew
            )
        }

        present()
        linkState.close()
        #expect(focusCount == 0)

        present()
        linkState.dismiss()
        #expect(linkState.active == nil)
        #expect(focusCount == 1)

        // A second dismissal has nothing to close, and must not take focus.
        linkState.dismiss()
        #expect(focusCount == 1)
    }
}
