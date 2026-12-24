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

import { syntaxTree } from "@codemirror/language";
import { EditorState, Range } from "@codemirror/state";
import { Decoration, DecorationSet, WidgetType } from "@codemirror/view";
import type { SyntaxNode, SyntaxNodeRef } from "@lezer/common";

import { linkParts, linkTarget } from "./links";

const HIDDEN_MARKERS = new Set(["EmphasisMark", "CodeMark", "StrikethroughMark", "QuoteMark"]);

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
        }
    }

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
        if (node.name === "Link") {
            const visible = parts.hasVisibleLabel ? parts.label : parts.url;
            mark("cm-link-target", visible.from, visible.to);
        }
    };

    const decorateNode = (node: SyntaxNodeRef) => {
        const { name, from, to } = node;

        if (name === "HeaderMark") {
            const line = state.doc.lineAt(from);
            if (!/^#{1,6}\s+\S/.test(line.text)) return;
            hide(from, state.sliceDoc(to, to + 1) === " " ? to + 1 : to);
        } else if (HIDDEN_MARKERS.has(name)) {
            hide(from, to);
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

const CODE_NODES = new Set(["FencedCode", "CodeBlock", "InlineCode"]);

/// Code shows what was typed, even where that looks like a task or a tag.
function isInsideCode(start: SyntaxNode): boolean {
    for (let node: SyntaxNode | null = start; node; node = node.parent) {
        if (CODE_NODES.has(node.name)) return true;
    }
    return false;
}
