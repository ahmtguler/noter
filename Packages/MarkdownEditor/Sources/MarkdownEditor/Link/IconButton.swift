import AppKit
import SwiftUI

/// Small hover/press-aware icon button used inside the link popovers.
/// Mirrors the styling used in Noter's switcher / palette rows so the
/// popovers feel native to the app even though they live in the package.
struct IconButton: View {
    let systemName: String
    let tooltip: String
    var tint: Color?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(tint.map { AnyShapeStyle($0) }
                    ?? AnyShapeStyle(HierarchicalShapeStyle.primary))
        }
        .buttonStyle(IconButtonStyle())
        .accessibilityLabel(tooltip)
        .background(NativeTooltipBridge(text: tooltip))
    }
}

private struct IconButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(isEnabled ? 1 : 0.35)
            .frame(width: 24, height: 24)
            .background(background(isPressed: configuration.isPressed))
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .contentShape(Rectangle())
            .onHover { isHovering = $0 }
    }

    private func background(isPressed: Bool) -> Color {
        guard isEnabled else { return .clear }
        if isPressed {
            return Color.primary.opacity(0.15)
        }
        return isHovering ? Color.primary.opacity(0.08) : .clear
    }
}

/// Internal AppKit tooltip bridge — SwiftUI's `.help()` doesn't surface on
/// borderless icon buttons inside an NSPopover.
private struct NativeTooltipBridge: NSViewRepresentable {
    let text: String

    func makeNSView(context _: Context) -> NSView {
        let view = NSView()
        view.toolTip = text
        return view
    }

    func updateNSView(_ nsView: NSView, context _: Context) {
        nsView.toolTip = text
    }
}
