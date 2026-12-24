import AppKit
import MarkdownEditor
@testable import Noter
import SwiftUI
import Testing

/// Lays the toolbar out in a window that is never ordered in.
@MainActor
struct ToolbarTests {
    /// 380 is the popup's minimum width, set in RootView.
    @Test(arguments: [380, 540] as [CGFloat])
    func everyButtonFitsInsideThePopup(width: CGFloat) throws {
        let (window, buttons) = layOut(width: width)
        #expect(buttons.count == 14)
        let bounds = try #require(window.contentView).bounds
        for button in buttons {
            let frame = button.convert(button.bounds, to: window.contentView)
            #expect(bounds.contains(frame), "\(button.toolTip ?? "") at \(frame)")
        }
    }

    @Test
    func pillsAreAllTheSameSize() {
        let (_, buttons) = layOut(width: 540)
        #expect(buttons.allSatisfy { $0.frame.size == NSSize(width: 26, height: 22) })
    }

    @Test
    func buttonsNeverTakeFocusFromTheEditor() {
        let (_, buttons) = layOut(width: 540)
        #expect(buttons.allSatisfy { $0.refusesFirstResponder && !$0.acceptsFirstResponder })
    }

    @Test
    func togglesAnnounceNameAndStateButActionsDoNot() throws {
        let (_, buttons) = layOut(width: 540)
        let bold = try #require(buttons.first { $0.toolTip == "Bold (⌘B)" }?.cell)
        #expect(bold.accessibilityLabel() == "Bold")
        #expect(bold.accessibilitySubrole() == .toggle)
        #expect(bold.accessibilityValue() as? Int == 0)

        let link = try #require(buttons.first { $0.toolTip == "Link (⇧⌘K)" }?.cell)
        #expect(link.accessibilityLabel() == "Link")
        #expect(link.accessibilityRole() == .button)
    }

    private func layOut(
        width: CGFloat,
        commands: MarkdownCommands = MarkdownCommands()
    ) -> (NSWindow, [FocusPreservingButton]) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: width, height: 36),
            styleMask: .borderless,
            backing: .buffered,
            defer: true
        )
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: ToolbarView(commands: commands))
        host.sizingOptions = []
        host.frame = NSRect(x: 0, y: 0, width: width, height: 36)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        return (window, buttons(in: host))
    }

    private func buttons(in view: NSView) -> [FocusPreservingButton] {
        view.subviews.flatMap { subview in
            (subview as? FocusPreservingButton).map { [$0] } ?? buttons(in: subview)
        }
    }
}
