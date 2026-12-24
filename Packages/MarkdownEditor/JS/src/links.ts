// Reads links out of the syntax tree. Shared by the live preview, which hides
// their syntax, and the click and hover handlers, so the two can't disagree
// about what is a link.

import { syntaxTree } from "@codemirror/language";
import { EditorState } from "@codemirror/state";
import type { SyntaxNode } from "@lezer/common";

import { decodeLinkDestination } from "./linkDestination";

interface Span {
    from: number;
    to: number;
}

/// The pieces of `[label](url)` or `![label](url)`.
export interface LinkParts {
    label: Span;
    url: Span;
    /// False for `[](url)`, which would vanish if its syntax were hidden.
    hasVisibleLabel: boolean;
}

/// Something in the note that opens when clicked.
export interface LinkTarget extends Span {
    url: string;
    /// The part the user sees: the label, or the address if there is none.
    visible: Span;
    /// Whether it has the `[label](url)` form the inspect popover can rewrite.
    editable: boolean;
}

/// Takes apart a Link or Image node. Returns null when it has no destination:
/// the parser also produces Link nodes for `[TODO]`, `[[Wiki]]` and
/// `[text][ref]`. An address inside the label doesn't count as one either.
export function linkParts(state: EditorState, node: SyntaxNode): LinkParts | null {
    const marks = node.getChildren("LinkMark");
    const open = marks[0];
    const close = marks.find((mark) => state.sliceDoc(mark.from, mark.to) === "]");
    if (!open || !close) return null;
    const url = node.getChildren("URL").find((child) => child.from > close.to);
    if (!url) return null;
    const label = { from: open.to, to: close.from };
    return {
        label,
        url: { from: url.from, to: url.to },
        hasVisibleLabel: state.sliceDoc(label.from, label.to).trim() !== "",
    };
}

/// Returns the link covering `pos`, looking to its right by default.
export function linkTargetAt(
    state: EditorState,
    pos: number,
    side: -1 | 1 = 1
): LinkTarget | null {
    return linkTarget(state, syntaxTree(state).resolveInner(pos, side));
}

/// Returns the link `start` belongs to: the enclosing `[label](url)` if there
/// is one, otherwise the bare address it sits on.
export function linkTarget(state: EditorState, start: SyntaxNode): LinkTarget | null {
    let address: SyntaxNode | null = null;
    for (let node: SyntaxNode | null = start; node; node = node.parent) {
        if (node.name === "URL") {
            address = node;
        } else if (node.name === "Image") {
            // An image's address isn't somewhere to go, but the image may be
            // the label of a link that is.
            address = null;
        } else if (node.name === "Link") {
            const parts = linkParts(state, node);
            if (!parts) continue;
            return {
                from: node.from,
                to: node.to,
                url: decodeLinkDestination(state.sliceDoc(parts.url.from, parts.url.to)),
                visible: parts.hasVisibleLabel ? parts.label : parts.url,
                editable: true,
            };
        }
    }
    if (!address) return null;
    const { from, to } = address;
    return {
        from,
        to,
        url: decodeLinkDestination(state.sliceDoc(from, to)),
        visible: { from, to },
        editable: false,
    };
}
