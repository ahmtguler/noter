import AppKit

/// Frame maths for the popup. Pure, so it can be tested without a window.
enum PopupGeometry {
    private static let snapMargin: CGFloat = 16

    /// Scales with the font size so the layout stays proportional.
    static func defaultSize(for preference: EditorFontSizePreference) -> NSSize {
        switch preference {
        case .small: NSSize(width: 480, height: 640)
        case .medium: NSSize(width: 540, height: 700)
        case .large: NSSize(width: 600, height: 760)
        }
    }

    /// Whether `size` is one of the defaults, i.e. the user hasn't resized the
    /// popup by hand. Tolerates sub-pixel rounding.
    static func isDefaultSize(_ size: NSSize) -> Bool {
        EditorFontSizePreference.allCases.contains { preference in
            let target = defaultSize(for: preference)
            return abs(size.width - target.width) < 0.5 && abs(size.height - target.height) < 0.5
        }
    }

    /// The slot in the top-right corner of `visible`, shrunk if it wouldn't fit.
    static func snappedFrame(size: NSSize, in visible: NSRect) -> NSRect {
        let fitted = NSSize(
            width: min(size.width, visible.width - 2 * snapMargin),
            height: min(size.height, visible.height - 2 * snapMargin)
        )
        return NSRect(
            x: visible.maxX - fitted.width - snapMargin,
            y: visible.maxY - fitted.height - snapMargin,
            width: fitted.width,
            height: fitted.height
        )
    }

    /// `frame` at a new size with its top-right corner held still, so the resize
    /// feels anchored where the user put the popup, then nudged on screen.
    static func resizedFrame(_ frame: NSRect, to size: NSSize, in visible: NSRect?) -> NSRect {
        var resized = NSRect(
            x: frame.maxX - size.width,
            y: frame.maxY - size.height,
            width: size.width,
            height: size.height
        )
        guard let visible else { return resized }
        resized.origin.x = max(min(resized.minX, visible.maxX - size.width), visible.minX)
        // Top edge last: on a screen too short for the popup, the title bar has
        // to stay reachable.
        resized.origin.y = min(max(resized.minY, visible.minY), visible.maxY - size.height)
        return resized
    }
}

extension PopupPanel {
    /// Looked up by type: with Preferences open the key window isn't the popup.
    static var current: PopupPanel? {
        NSApp.windows.lazy.compactMap { $0 as? PopupPanel }.first
    }

    /// `visibleFrame` already excludes the menu bar and the Dock.
    private var visibleScreenFrame: NSRect? {
        (screen ?? NSScreen.main)?.visibleFrame
    }

    func snapToTopRight(for preference: EditorFontSizePreference) {
        guard let visible = visibleScreenFrame else { return }
        let size = PopupGeometry.defaultSize(for: preference)
        setFrame(PopupGeometry.snappedFrame(size: size, in: visible), display: true, animate: true)
    }

    /// Follows a font size change, unless the user has picked their own size.
    func resizeIfAtDefault(for preference: EditorFontSizePreference) {
        guard PopupGeometry.isDefaultSize(frame.size) else { return }
        let size = PopupGeometry.defaultSize(for: preference)
        setFrame(PopupGeometry.resizedFrame(frame, to: size, in: visibleScreenFrame), display: true, animate: true)
    }
}
