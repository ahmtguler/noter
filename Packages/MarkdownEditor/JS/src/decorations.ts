// Computes what the live preview hides, replaces and styles. The document
// stays plain markdown; only its presentation changes.
//
// Works from an EditorState and a list of ranges, without a view, so it can be
// tested in plain Node.
//
// Special-cases handled:
// - HeaderMark only hides once the heading has actual content; before that,
//   the user can see what they're typing.
// - When hiding HeaderMark we also swallow the trailing space so the rendered
//   heading text is left-flush.
// - Task lines (`- [ ] …` or `- [x] …`) collapse the entire prefix into a
//   single CheckboxWidget. Clicking the widget toggles the task.
// - Numbered list markers (`1.`, `2.` …) get a subtle accent tint.
// - Plain bullet markers (`-`, `*`, `+`) get replaced with `•`.
// - Link syntax only hides when a visible label is left to stand for it.
// - Code fences only hide once the block is closed; an open one turns the rest
//   of the note into code, and the fence is what explains it.
// - Block quotes and code blocks are styled per line, because CodeMirror has no
//   element around a group of lines to put a bar or a background on.

import { syntaxTree } from "@codemirror/language";
import { EditorState, Range } from "@codemirror/state";
import { Decoration, DecorationSet, WidgetType } from "@codemirror/view";
import type { SyntaxNode, SyntaxNodeRef } from "@lezer/common";

import { linkParts, linkTarget } from "./links";

const HIDDEN_MARKERS = new Set(["EmphasisMark", "StrikethroughMark"]);

const TASK_LINE_REGEX = /^(\s*)([-*+])(\s+)(\[)([xX ])(\])(\s)/;

export class BulletWidget extends WidgetType {
    constructor(private readonly char: string) {
        super();
    }
    eq(other: WidgetType): boolean {
        return other instanceof BulletWidget && other.char === this.char;
    }
    toDOM(): HTMLElement {
        const span = document.createElement("span");
        span.className = "cm-bullet-widget";
        span.textContent = this.char;
        return span;
    }
    ignoreEvent(): boolean {
        return false;
    }
}

export class CheckboxWidget extends WidgetType {
    constructor(readonly checked: boolean) {
        super();
    }
    eq(other: WidgetType): boolean {
        return other instanceof CheckboxWidget && other.checked === this.checked;
    }
    toDOM(): HTMLElement {
        const span = document.createElement("span");
        span.className = "cm-task-checkbox" + (this.checked ? " cm-task-checkbox-checked" : "");
        span.setAttribute("role", "checkbox");
        // Names the box; the task's own text follows it in the line.
        span.setAttribute("aria-label", "Done");
        span.setAttribute("aria-checked", String(this.checked));
        // Intentionally no inner glyph. A checkmark character has its own
        // baseline metrics that pushed the inline-block box taller than the
        // surrounding line, which made the line jump on toggle. A simple
        // colour fill is enough to communicate "checked".
        return span;
    }
    ignoreEvent(): boolean {
        return false;
    }
}

interface TaskPrefix {
    from: number;
    to: number;
}

interface LineStyle {
    classes: Set<string>;
    quoteDepth: number;
}

export function computeDecorations(
    state: EditorState,
    ranges: readonly { from: number; to: number }[]
): DecorationSet {
    const decos: Range<Decoration>[] = [];
    const tree = syntaxTree(state);
    // A node that spans two ranges is visited once for each of them.
    const seen = new Set<string>();

    const add = (decoration: Decoration, from: number, to: number) => {
        if (to > from) decos.push(decoration.range(from, to));
    };
    const mark = (className: string, from: number, to: number) =>
        add(Decoration.mark({ class: className }), from, to);
    /// Hides a range line by line: a plugin may not replace line breaks.
    const hide = (from: number, to: number) => {
        for (let pos = from; pos < to; ) {
            const lineEnd = state.doc.lineAt(pos).to;
            add(Decoration.replace({}), pos, Math.min(lineEnd, to));
            pos = lineEnd + 1;
        }
    };

    // Pass 1: identify task lines so we can collapse the whole prefix into
    // a checkbox widget instead of showing `- [ ] `.
    const tasks = new Map<number, TaskPrefix>();
    for (const { from, to } of ranges) {
        const last = state.doc.lineAt(to).number;
        for (let n = state.doc.lineAt(from).number; n <= last; n++) {
            if (tasks.has(n)) continue;
            const line = state.doc.line(n);
            const match = line.text.match(TASK_LINE_REGEX);
            if (!match) continue;
            const task = { from: line.from + match[1].length, to: line.from + match[0].length };
            if (isInsideCode(tree.resolveInner(task.from, 1))) continue;
            tasks.set(n, task);
            const checked = match[5] !== " ";
            add(Decoration.replace({ widget: new CheckboxWidget(checked) }), task.from, task.to);
            if (checked) mark("cm-task-done", task.to, line.to);
        }
    }

    /// Skips the space that separates a hidden marker from its text.
    const afterSpace = (pos: number) => (state.sliceDoc(pos, pos + 1) === " " ? pos + 1 : pos);

    const lineStyles = new Map<number, LineStyle>();
    /// Styles the lines of a block, limited to the range being drawn.
    const styleLines = (node: SyntaxNodeRef, range: { from: number; to: number }) => {
        const quoteDepth = node.name === "Blockquote" ? depthOf(node.node) : 0;
        const closed = node.name === "FencedCode" && isClosedFence(node.node);
        const first = state.doc.lineAt(node.from).number;
        const last = state.doc.lineAt(node.to).number;
        const start = Math.max(first, state.doc.lineAt(range.from).number);
        const end = Math.min(last, state.doc.lineAt(range.to).number);
        for (let n = start; n <= end; n++) {
            const style = lineStyles.get(n) ?? { classes: new Set<string>(), quoteDepth: 0 };
            lineStyles.set(n, style);
            if (quoteDepth > 0) {
                style.classes.add("cm-quote-line");
                style.quoteDepth = Math.max(style.quoteDepth, quoteDepth);
                continue;
            }
            style.classes.add("cm-code-line");
            if (n === first) style.classes.add("cm-code-first");
            if (n === last) style.classes.add("cm-code-last");
            if (closed && (n === first || n === last)) style.classes.add("cm-code-fence");
        }
    };

    const decorateLinkOrImage = (node: SyntaxNode) => {
        const parts = linkParts(state, node);
        if (!parts) {
            // `[TODO]` or `[[Wiki]]`: ordinary text that happens to have
            // brackets, so they shouldn't be dimmed like syntax.
            for (const bracket of node.getChildren("LinkMark")) {
                mark("cm-literal", bracket.from, bracket.to);
            }
            return;
        }
        // Without a label there would be nothing left to see or click, so
        // `![](photo.png)` and `[](https://…)` stay as they were typed.
        if (parts.hasVisibleLabel) {
            hide(node.from, parts.label.from);
            hide(parts.label.to, node.to);
        }
        if (node.name === "Image") {
            if (parts.hasVisibleLabel) mark("cm-image-alt", parts.label.from, parts.label.to);
        } else {
            const visible = parts.hasVisibleLabel ? parts.label : parts.url;
            mark("cm-link-target", visible.from, visible.to);
        }
    };

    const decorateNode = (node: SyntaxNodeRef) => {
        const { name, from, to } = node;

        if (name === "HeaderMark") {
            // Test the heading rather than the line, which starts with
            // something else when the heading is inside a quote.
            const heading = node.node.parent;
            if (!heading || !/^#{1,6}\s+\S/.test(state.sliceDoc(heading.from, heading.to))) return;
            hide(from, afterSpace(to));
        } else if (name === "QuoteMark") {
            hide(from, afterSpace(to));
        } else if (HIDDEN_MARKERS.has(name)) {
            hide(from, to);
        } else if (name === "CodeMark") {
            const code = node.node.parent;
            if (code?.name !== "FencedCode" || isClosedFence(code)) hide(from, to);
        } else if (name === "InlineCode") {
            // Only what is between the backticks, so the pill hugs the text.
            const marks = node.node.getChildren("CodeMark");
            mark("cm-inline-code", marks[0]?.to ?? from, marks[1]?.from ?? to);
        } else if (name === "Link" || name === "Image") {
            decorateLinkOrImage(node.node);
        } else if (name === "Autolink") {
            for (const bracket of node.node.getChildren("LinkMark")) {
                hide(bracket.from, bracket.to);
            }
        } else if (name === "URL") {
            const target = linkTarget(state, node.node);
            if (target && !target.editable) mark("cm-link-target", from, to);
        } else if (name === "ListMark") {
            const text = state.sliceDoc(from, to);
            if (text === "-" || text === "*" || text === "+") {
                add(Decoration.replace({ widget: new BulletWidget("•") }), from, to);
            } else if (/^\d+\.$/.test(text)) {
                mark("cm-numbered-marker", from, to);
            }
        }
    };

    // Pass 2: tree iteration for everything else.
    for (const { from, to } of ranges) {
        tree.iterate({
            from,
            to,
            enter(node) {
                // Before the check for repeats: each range draws its own lines.
                if (BLOCK_NODES.has(node.name)) styleLines(node, { from, to });
                const key = `${node.name}:${node.from}:${node.to}`;
                if (seen.has(key)) return;
                seen.add(key);
                // Skip nodes inside a task prefix — already covered by the
                // checkbox widget above.
                const task = tasks.get(state.doc.lineAt(node.from).number);
                if (task && node.from >= task.from && node.to <= task.to) return;
                decorateNode(node);
            },
        });
    }

    for (const [number, { classes, quoteDepth }] of lineStyles) {
        const spec = {
            class: [...classes].join(" "),
            attributes: quoteDepth > 0 ? { style: `--cm-quote-depth: ${quoteDepth}` } : undefined,
        };
        decos.push(Decoration.line(spec).range(state.doc.line(number).from));
    }

    // Pass 3: HTML underline `<u>...</u>`. The markdown parser doesn't tag
    // raw HTML, so we drive this purely from text. Same deal as a markdown
    // mark: hide the open/close tags, decorate the inner range as underlined.
    const UNDERLINE_REGEX = /<u>([^<]*?)<\/u>/g;
    for (const { from, to } of ranges) {
        for (const match of state.sliceDoc(from, to).matchAll(UNDERLINE_REGEX)) {
            const start = from + match.index;
            if (isInsideCode(tree.resolveInner(start, 1))) continue;
            const innerStart = start + "<u>".length;
            const innerEnd = innerStart + match[1].length;
            hide(start, innerStart);
            mark("cm-html-underline", innerStart, innerEnd);
            hide(innerEnd, innerEnd + "</u>".length);
        }
    }

    return Decoration.set(decos, true);
}

const BLOCK_NODES = new Set(["Blockquote", "FencedCode", "CodeBlock"]);

/// How many quotes deep a Blockquote is, counting itself.
function depthOf(quote: SyntaxNode): number {
    let depth = 0;
    for (let node: SyntaxNode | null = quote; node; node = node.parent) {
        if (node.name === "Blockquote") depth += 1;
    }
    return depth;
}

function isClosedFence(fencedCode: SyntaxNode): boolean {
    return fencedCode.getChildren("CodeMark").length > 1;
}

const CODE_NODES = new Set(["FencedCode", "CodeBlock", "InlineCode"]);

/// Code shows what was typed, even where that looks like a task or a tag.
function isInsideCode(start: SyntaxNode): boolean {
    for (let node: SyntaxNode | null = start; node; node = node.parent) {
        if (CODE_NODES.has(node.name)) return true;
    }
    return false;
}
