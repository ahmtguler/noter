import SwiftUI

// Pieces shared by the ⌘P switcher and the ⌘K palette.

extension View {
    /// The floating panel both overlays sit in: arrow cursor, blur, rounded
    /// corners, hairline border and shadow.
    ///
    /// `ArrowCursorArea` covers the whole panel, *including* any text field;
    /// scoping it to just the list didn't work, because SwiftUI's hosting layout
    /// absorbed the lookup before AppKit got it.
    /// Read "Floating overlays" in AGENTS.md before touching cursor handling:
    /// RootView also has the editor suppress its own I-beam while an overlay is
    /// up, so no run-loop-deferred `NSCursor.set` race is needed.
    func overlayPanelChrome() -> some View {
        let shape = RoundedRectangle(cornerRadius: 10)
        return background(ArrowCursorArea())
            // hudWindow is a more aggressive blur with stronger transparency
            // than .popover, so the panel feels "floaty" rather than solid.
            .background(VisualEffectBackground(material: .hudWindow, blendingMode: .withinWindow))
            .clipShape(shape)
            // `primary` flips with the theme; a white hairline vanished against
            // the light one.
            .overlay(shape.strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.35), radius: 30, y: 12)
    }

    /// Reports the arrow-key selection, which is otherwise only a color.
    /// Goes on the row's button, the element VoiceOver lands on.
    func accessibilitySelected(_ isSelected: Bool) -> some View {
        accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// Padding, highlight and hit area of a selectable row.
    func overlayRow(isSelected: Bool, isEnabled: Bool = true) -> some View {
        modifier(OverlayRowStyle(isSelected: isSelected, isEnabled: isEnabled))
    }
}

private struct OverlayRowStyle: ViewModifier {
    let isSelected: Bool
    let isEnabled: Bool

    @State private var isHovering = false

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8).fill(fill))
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            // contentShape AFTER the outer padding so the whole row rect
            // (including the spacer between the title and the icons) is
            // hit-testable for the wrapping Button. Without this, the Spacer
            // region wasn't registering clicks.
            .contentShape(Rectangle())
            .onHover { isHovering = isEnabled && $0 }
    }

    private var fill: Color {
        if isSelected {
            return Color.accentColor.opacity(0.22)
        }
        if isHovering {
            return Color.primary.opacity(0.08)
        }
        return .clear
    }
}

/// Hover-aware icon button with a tooltip. Wrapped in a SwiftUI Button so
/// the click is consumed and doesn't bubble up to the row's button —
/// without this the row's commit-selection handler ran in the same tick,
/// closing the switcher before the user could see the pin/delete take
/// effect.
struct OverlayRowIconButton: View {
    let systemName: String
    let tooltip: String
    var tint: Color?
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(tint.map { AnyShapeStyle($0) }
                    ?? AnyShapeStyle(HierarchicalShapeStyle.secondary))
                .frame(width: 26, height: 24)
                .background(
                    RoundedRectangle(cornerRadius: 5)
                        // Stronger fill than the row's hover tint so the
                        // icon's hit-target is distinguishable when the row
                        // itself is also highlighted underneath.
                        .fill(isHovering ? Color.primary.opacity(0.18) : .clear)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .background(NativeTooltip(text: tooltip))
        .accessibilityLabel(tooltip)
    }
}

/// Shown in place of a list that has nothing in it.
struct OverlayEmptyState: View {
    let systemName: String
    let message: String

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: systemName)
                .font(.system(size: 24, weight: .light))
                .foregroundStyle(.tertiary)
            Text(message)
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 36)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(message)
    }
}
