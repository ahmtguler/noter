import AppKit
import MarkdownEditor
import SwiftUI

/// One control in the formatting toolbar, showing either an SF Symbol or a
/// short text label. AppKit rather than a SwiftUI `Button` so clicking it can't
/// take focus from the editor.
struct ToolbarButton: NSViewRepresentable {
    enum Face {
        case symbol(String)
        case text(String)
    }

    struct Model {
        let face: Face
        let name: String
        let shortcut: String?
        /// The style this button toggles, if it has an on/off state.
        let style: MarkdownStyle?
        let action: () -> Void
    }

    let button: Model
    /// nil for one-off actions, which have no state to show or announce.
    let isActive: Bool?
    let width: CGFloat

    func makeNSView(context: Context) -> FocusPreservingButton {
        let view = FocusPreservingButton()
        view.bezelStyle = .smallSquare
        view.isBordered = false
        view.target = context.coordinator
        view.action = #selector(Coordinator.click)
        view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            view.widthAnchor.constraint(equalToConstant: width),
            view.heightAnchor.constraint(equalToConstant: 22)
        ])
        return view
    }

    func updateNSView(_ view: FocusPreservingButton, context: Context) {
        context.coordinator.action = button.action
        let isOn = isActive ?? false
        let color = isOn ? activeForegroundColor : inactiveForegroundColor
        switch button.face {
        case let .symbol(symbol):
            view.imagePosition = .imageOnly
            view.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
                .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 13, weight: .regular))
        case let .text(text):
            view.font = .systemFont(ofSize: 12, weight: .semibold)
            view.title = text
        }
        view.contentTintColor = color
        view.isHighlightedAsActive = isOn
        view.toolTip = button.shortcut.map { "\(button.name) (\($0))" } ?? button.name
        // On the cell: that's the element VoiceOver sees, not the button.
        view.cell?.setAccessibilityLabel(button.name)
        if let isActive {
            view.cell?.setAccessibilityRole(.checkBox)
            view.cell?.setAccessibilitySubrole(.toggle)
            view.cell?.setAccessibilityValue(isActive ? 1 : 0)
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(action: button.action)
    }

    final class Coordinator: NSObject {
        var action: () -> Void

        init(action: @escaping () -> Void) {
            self.action = action
        }

        @objc func click() {
            action()
        }
    }
}

private let activeForegroundColor = NSColor.labelColor
/// Dynamic color so the inactive tone tracks the window's appearance live.
/// `NSColor.secondaryLabelColor.withAlphaComponent(_:)` returns a static
/// color resolved at call time, which froze the toolbar to light-mode tones.
private let inactiveForegroundColor: NSColor = .init(name: nil) { appearance in
    let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    return isDark
        ? NSColor.white.withAlphaComponent(0.55)
        : NSColor.black.withAlphaComponent(0.55)
}

/// `NSButton` subclass that refuses to become first responder. Without this,
/// clicking a toolbar button shifts the window's first responder away from
/// the editor and drops the selection. Also draws the pill behind the button.
final class FocusPreservingButton: NSButton {
    var isHighlightedAsActive = false {
        didSet { updatePill() }
    }

    private var isHovering = false {
        didSet { updatePill() }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 4
        // `.inVisibleRect` keeps the area in step with the button's size.
        addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self
        ))
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("not used from a nib")
    }

    /// Symbols carry their own alignment insets, which would otherwise give each
    /// button's pill a different height.
    override var alignmentRectInsets: NSEdgeInsets {
        NSEdgeInsetsZero
    }

    override var refusesFirstResponder: Bool {
        get { true }
        set {}
    }

    override var acceptsFirstResponder: Bool {
        false
    }

    override func mouseEntered(with _: NSEvent) {
        isHovering = true
    }

    override func mouseExited(with _: NSEvent) {
        isHovering = false
    }

    /// Layer colors are resolved once, so they need redoing for a new theme.
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updatePill()
    }

    private func updatePill() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let color: NSColor = if isHighlightedAsActive {
                .controlAccentColor.withAlphaComponent(isHovering ? 0.28 : 0.18)
            } else if isHovering {
                .labelColor.withAlphaComponent(0.08)
            } else {
                .clear
            }
            layer?.backgroundColor = color.cgColor
        }
    }
}
