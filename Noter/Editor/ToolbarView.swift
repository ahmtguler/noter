import MarkdownEditor
import SwiftUI

/// Bottom formatting toolbar. Centered horizontally with three groups:
/// 1. Headings + inline formatting (bold/italic/strike/underline) + link
/// 2. Code block + inline code + blockquote
/// 3. Lists (bullet / numbered / todo)
///
/// Each control invokes a method on `MarkdownCommands`. Active styles render
/// at full label color with a soft accent-tinted pill background.
struct ToolbarView: View {
    @ObservedObject var commands: MarkdownCommands

    var body: some View {
        // At its regular size the row is wider than the narrowest popup, which
        // used to push the outermost buttons out of the window.
        ViewThatFits(in: .horizontal) {
            row(.regular)
            row(.compact)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 36)
        .background(.ultraThinMaterial)
        .overlay(Divider(), alignment: .top)
    }

    private struct Metrics {
        let buttonWidth: CGFloat
        let spacing: CGFloat
        let dividerPadding: CGFloat

        static let regular = Metrics(buttonWidth: 26, spacing: 2, dividerPadding: 6)
        static let compact = Metrics(buttonWidth: 24, spacing: 1, dividerPadding: 2)
    }

    private func row(_ metrics: Metrics) -> some View {
        HStack(spacing: metrics.spacing) {
            ForEach(items.indices, id: \.self) { index in
                switch items[index] {
                case let .button(button):
                    ToolbarButton(
                        button: button,
                        isActive: button.style.map(commands.activeStyles.contains),
                        width: metrics.buttonWidth
                    )
                case .divider:
                    Rectangle()
                        .fill(.separator)
                        .frame(width: 1, height: 16)
                        .padding(.horizontal, metrics.dividerPadding)
                }
            }
        }
        .padding(.horizontal, 8)
    }

    private enum Item {
        case button(ToolbarButton.Model)
        case divider
    }

    /// Items without a `style` are one-off actions with no on/off state.
    private var items: [Item] {
        [
            heading(1, style: .heading1),
            heading(2, style: .heading2),
            heading(3, style: .heading3),
            icon("bold", "Bold", "⌘B", style: .bold) { commands.bold() },
            icon("italic", "Italic", "⌘I", style: .italic) { commands.italic() },
            icon("strikethrough", "Strikethrough", "⇧⌘X", style: .strikethrough) { commands.strikethrough() },
            icon("underline", "Underline", "⌘U", style: .underline) { commands.underline() },
            icon("link", "Link", "⇧⌘K") { commands.link() },
            .divider,
            icon("chevron.left.forwardslash.chevron.right", "Inline code", "⌘E", style: .code) { commands.code() },
            icon("curlybraces", "Code block") { commands.codeBlock() },
            icon("quote.opening", "Block quote", style: .quote) { commands.quote() },
            .divider,
            icon("list.bullet", "Bullet list", "⇧⌘8", style: .bulletList) { commands.bulletList() },
            icon("list.number", "Numbered list", "⇧⌘7", style: .numberedList) { commands.numberedList() },
            icon("checklist", "To-do", "⇧⌘T", style: .todoList) { commands.todo() }
        ]
    }

    private func heading(_ level: Int, style: MarkdownStyle) -> Item {
        .button(ToolbarButton.Model(
            face: .text("H\(level)"),
            name: "Heading \(level)",
            shortcut: "⌥⌘\(level)",
            style: style
        ) { commands.heading(level) })
    }

    private func icon(
        _ symbol: String,
        _ name: String,
        _ shortcut: String? = nil,
        style: MarkdownStyle? = nil,
        action: @escaping () -> Void
    ) -> Item {
        .button(ToolbarButton.Model(
            face: .symbol(symbol),
            name: name,
            shortcut: shortcut,
            style: style,
            action: action
        ))
    }
}
