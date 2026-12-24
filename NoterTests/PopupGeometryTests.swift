import AppKit
@testable import Noter
import Testing

struct PopupGeometryTests {
    private let screen = NSRect(x: 0, y: 0, width: 1440, height: 875)

    @Test
    func snapsToTheTopRightWithAMargin() {
        let frame = PopupGeometry.snappedFrame(size: NSSize(width: 540, height: 700), in: screen)
        #expect(frame == NSRect(x: 884, y: 159, width: 540, height: 700))
    }

    @Test
    func snappingShrinksToASmallScreen() {
        let small = NSRect(x: 100, y: 50, width: 500, height: 600)
        let frame = PopupGeometry.snappedFrame(size: NSSize(width: 600, height: 760), in: small)
        #expect(frame == small.insetBy(dx: 16, dy: 16))
    }

    @Test
    func recognisesDefaultSizesDespiteRounding() {
        for preference in EditorFontSizePreference.allCases {
            var size = PopupGeometry.defaultSize(for: preference)
            size.width += 0.25
            #expect(PopupGeometry.isDefaultSize(size))
        }
        #expect(!PopupGeometry.isDefaultSize(NSSize(width: 541, height: 700)))
    }

    /// Otherwise a popup that was never resized by hand would ignore font size
    /// changes.
    @Test @MainActor
    func aNewPopupStartsAtADefaultSize() {
        #expect(PopupGeometry.isDefaultSize(PopupPanel().frame.size))
    }

    @Test
    func resizingHoldsTheTopRightCorner() {
        let frame = NSRect(x: 600, y: 150, width: 540, height: 700)
        let resized = PopupGeometry.resizedFrame(frame, to: NSSize(width: 480, height: 640), in: screen)
        #expect(resized == NSRect(x: 660, y: 210, width: 480, height: 640))
    }

    @Test
    func resizingStaysOnScreen() {
        // Growing from the bottom-left corner would push past both edges.
        let frame = NSRect(x: 0, y: 0, width: 480, height: 640)
        let resized = PopupGeometry.resizedFrame(frame, to: NSSize(width: 600, height: 760), in: screen)
        #expect(resized.origin == .zero)
    }

    @Test
    func resizingOnAShortScreenKeepsTheTitleBarVisible() {
        let short = NSRect(x: 0, y: 0, width: 1440, height: 650)
        let frame = NSRect(x: 0, y: 10, width: 480, height: 640)
        let resized = PopupGeometry.resizedFrame(frame, to: NSSize(width: 600, height: 760), in: short)
        #expect(resized.maxY == short.maxY)
    }
}
