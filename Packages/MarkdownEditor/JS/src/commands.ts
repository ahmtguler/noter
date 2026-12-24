// Translates Swift bridge commands into CodeMirror state edits. Each command
// works with or without a selection: empty-selection actions either insert
// markers around the caret or toggle the current line's prefix; range actions
// wrap or toggle every covered line.

import { EditorView } from "@codemirror/view";
import { syntaxTree } from "@codemirror/language";
import { ChangeSpec, EditorSelection, EditorState, Line } from "@codemirror/state";
import type { SyntaxNode } from "@lezer/common";
import { BlockKind, BlockLine, parseBlockLine } from "./blockMarkers";
import {
    decodeLinkDestination,
    encodeLinkDestination,
    findLinkAround,
    parseLink,
} from "./linkDestination";
import { linkTargetAt } from "./links";

interface InlineWrap {
    prefix: string;
    suffix: string;
    /// Single-character markers (`*`, `_`) refuse to false-match the inner
    /// edge of doubled markers (`**`, `__`) so styles stack instead of
    /// unwrapping each other.
    singleCharMarker?: boolean;
}

const inlineWraps: Record<string, InlineWrap> = {
    bold: { prefix: "**", suffix: "**" },
    italic: { prefix: "*", suffix: "*", singleCharMarker: true },
    underline: { prefix: "<u>", suffix: "</u>" },
    strikethrough: { prefix: "~~", suffix: "~~" },
    code: { prefix: "`", suffix: "`", singleCharMarker: true },
};

const lineKinds: BlockKind[] = ["bulletList", "numberedList", "todo", "quote"];

export type PostFn = (msg: object) => void;

export function applyCommand(
    view: EditorView,
    command: string,
    arg: string | null,
    post: PostFn
) {
    if (command === "focus") {
        view.focus();
        return;
    }
    if (command === "heading") {
        const level = arg ? parseInt(arg, 10) : 1;
        applyHeading(view, level);
        return;
    }
    if (command === "link") {
        requestLinkPopover(view, post);
        return;
    }
    if (command === "linkApply") {
        applyLinkPayload(view, arg);
        return;
    }
    if (command === "linkRemove") {
        removeLinkPayload(view, arg);
        return;
    }
    if (command === "codeBlock") {
        applyCodeBlock(view);
        return;
    }
    const inline = inlineWraps[command];
    if (inline) {
        applyInlineWrap(view, inline);
        return;
    }
    const kind = lineKinds.find((name) => name === command);
    if (kind) {
        toggleBlockKind(view, kind);
    }
}

// MARK: - Inline wrap

function applyInlineWrap(view: EditorView, wrap: InlineWrap) {
    const { prefix, suffix, singleCharMarker } = wrap;
    const state = view.state;
    const range = state.selection.main;
    const doc = state.doc;
    const sliced = doc.sliceString(range.from, range.to);

    if (sliced.includes("\n")) {
        applyInlineWrapPerLine(view, wrap);
        return;
    }

    // Selection covers wrap markers themselves — strip them.
    if (isWrapped(sliced, wrap)) {
        const inner = sliced.slice(prefix.length, sliced.length - suffix.length);
        view.dispatch({
            changes: { from: range.from, to: range.to, insert: inner },
            selection: EditorSelection.single(range.from, range.from + inner.length),
            scrollIntoView: true,
        });
        return;
    }

    // Selection wrapped by surrounding markers — strip them.
    const outsideStart = range.from - prefix.length;
    const outsideEnd = range.to + suffix.length;
    if (outsideStart >= 0 && outsideEnd <= doc.length) {
        const leading = doc.sliceString(outsideStart, range.from);
        const trailing = doc.sliceString(range.to, outsideEnd);
        if (
            leading === prefix &&
            trailing === suffix &&
            !abutsDoubledMarker(doc, outsideStart, outsideEnd, prefix, !!singleCharMarker)
        ) {
            view.dispatch({
                changes: { from: outsideStart, to: outsideEnd, insert: sliced },
                selection: EditorSelection.single(outsideStart, outsideStart + sliced.length),
                scrollIntoView: true,
            });
            return;
        }
    }

    // Empty selection inside an existing wrap — unwrap.
    if (range.empty) {
        const surrounding = findEnclosingWrap(
            doc.toString(),
            range.from,
            prefix,
            suffix,
            !!singleCharMarker
        );
        if (surrounding) {
            const inner = doc.sliceString(surrounding.openEnd, surrounding.closeStart);
            view.dispatch({
                changes: {
                    from: surrounding.openStart,
                    to: surrounding.closeEnd,
                    insert: inner,
                },
                selection: EditorSelection.single(surrounding.openStart + inner.length),
                scrollIntoView: true,
            });
            return;
        }
        // No surrounding wrap: insert markers, place caret between them.
        view.dispatch({
            changes: { from: range.from, to: range.to, insert: prefix + suffix },
            selection: EditorSelection.single(range.from + prefix.length),
            scrollIntoView: true,
        });
        return;
    }

    // Default: wrap selection.
    const insert = prefix + sliced + suffix;
    view.dispatch({
        changes: { from: range.from, to: range.to, insert },
        selection: EditorSelection.single(
            range.from + prefix.length,
            range.from + prefix.length + sliced.length
        ),
        scrollIntoView: true,
    });
}

/// Inline styles end at the end of a block, so markers around several lines
/// style nothing and break up lists. Each line's text gets its own pair.
function applyInlineWrapPerLine(view: EditorView, wrap: InlineWrap) {
    const { state } = view;
    const { from, to } = state.selection.main;
    const segments = parsedSelection(view).flatMap(({ line, block }) => {
        const { indent, marker } = withQuotedMarker(block);
        const start = Math.max(from, line.from + indent.length + marker.length);
        const text = state.sliceDoc(start, Math.max(start, Math.min(to, line.to)));
        const trimmed = text.trim();
        if (!trimmed) return [];
        // Markers next to a space on the inside don't count as emphasis.
        const segmentStart = start + text.indexOf(trimmed);
        return [{ from: segmentStart, to: segmentStart + trimmed.length, text: trimmed }];
    });
    if (segments.length === 0) return;

    const { prefix, suffix } = wrap;
    const isRemoving = segments.every(({ text }) => isWrapped(text, wrap));
    const changes = state.changes(
        segments
            .filter(({ text }) => isRemoving || !isWrapped(text, wrap))
            .flatMap((segment): ChangeSpec[] =>
                isRemoving
                    ? [
                          { from: segment.from, to: segment.from + prefix.length },
                          { from: segment.to - suffix.length, to: segment.to },
                      ]
                    : [
                          { from: segment.from, insert: prefix },
                          { from: segment.to, insert: suffix },
                      ]
            )
    );
    view.dispatch({
        changes,
        // Takes in the outer markers, so the same command undoes itself.
        selection: EditorSelection.single(
            changes.mapPos(segments[0].from, -1),
            changes.mapPos(segments[segments.length - 1].to, 1)
        ),
        scrollIntoView: true,
    });
}

/// Whether `text` starts and ends with the style's own markers.
function isWrapped(text: string, { prefix, suffix, singleCharMarker }: InlineWrap): boolean {
    if (text.length < prefix.length + suffix.length) return false;
    if (!text.startsWith(prefix) || !text.endsWith(suffix)) return false;
    if (!singleCharMarker) return true;
    // `**bold**` starts with `*` too, but only `*a*` and `***a***` are italic.
    const run = text.length - text.replace(new RegExp(`^${escapeRegExp(prefix)}+`), "").length;
    return run % 2 === 1;
}

function abutsDoubledMarker(
    doc: { sliceString: (from: number, to: number) => string; length: number },
    outsideStart: number,
    outsideEnd: number,
    marker: string,
    singleChar: boolean
): boolean {
    if (!singleChar) return false;
    const before = outsideStart > 0 ? doc.sliceString(outsideStart - 1, outsideStart) : "";
    const after = outsideEnd < doc.length ? doc.sliceString(outsideEnd, outsideEnd + 1) : "";
    return before === marker || after === marker;
}

function findEnclosingWrap(
    fullText: string,
    position: number,
    prefix: string,
    suffix: string,
    singleChar: boolean
): { openStart: number; openEnd: number; closeStart: number; closeEnd: number } | null {
    const lineStart = fullText.lastIndexOf("\n", position - 1) + 1;
    const lineEnd = (() => {
        const idx = fullText.indexOf("\n", position);
        return idx === -1 ? fullText.length : idx;
    })();
    const line = fullText.slice(lineStart, lineEnd);
    const positionInLine = position - lineStart;
    const escapedPrefix = escapeRegExp(prefix);
    const escapedSuffix = escapeRegExp(suffix);
    const regex = new RegExp(`${escapedPrefix}([^\\n]+?)${escapedSuffix}`, "g");
    let match: RegExpExecArray | null;
    while ((match = regex.exec(line)) !== null) {
        const start = match.index;
        const end = match.index + match[0].length;
        if (start < positionInLine && positionInLine < end) {
            if (singleChar) {
                const before = start > 0 ? line[start - 1] : "";
                const after = end < line.length ? line[end] : "";
                if (before === prefix || after === prefix) continue;
            }
            return {
                openStart: lineStart + start,
                openEnd: lineStart + start + prefix.length,
                closeStart: lineStart + end - suffix.length,
                closeEnd: lineStart + end,
            };
        }
    }
    return null;
}

function escapeRegExp(s: string): string {
    return s.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
}

// MARK: - Block markers (headings, lists, quotes, to-dos)

function applyHeading(view: EditorView, level: number) {
    if (!(level >= 1 && level <= 6)) return;
    const marker = `${"#".repeat(level)} `;
    rewriteMarkers(
        view,
        (line) => line.kind === "heading" && line.level === level,
        // Headings don't nest, and four spaces of leftover list indentation
        // would turn one into a code block.
        () => ({ indent: "", marker })
    );
}

function toggleBlockKind(view: EditorView, kind: BlockKind) {
    if (kind === "quote") {
        toggleQuote(view);
        return;
    }
    const nextNumber = makeListNumbering();
    rewriteMarkers(
        view,
        (line) => line.kind === kind,
        (line) => ({ indent: line.indent, marker: markerFor(kind, line, nextNumber) })
    );
}

/// Unlike the other kinds a quote contains blocks, so its marker goes in front
/// of what the lines already hold instead of replacing it. It lands at the
/// indentation all of them share: any deeper and the rest, which is what nests
/// a list or indents code, would end up outside the quote.
function toggleQuote(view: EditorView) {
    const parsed = parsedSelection(view);
    const withText = parsed.filter(({ line }) => line.text.trim().length > 0);
    if (withText.length > 0 && withText.every(({ block }) => block.kind === "quote")) {
        applyMarkerEdits(view, withText.map((entry) => markerEdit(entry, entry.block.indent, "")));
        return;
    }
    const shared = sharedIndent(withText.length > 0 ? withText : parsed);
    // Blank lines are included, since one without a marker ends the quote.
    const edits = parsed.map(({ line, block }): MarkerEdit => {
        const from = line.from + Math.min(shared, block.indent.length);
        const isQuoted = block.kind === "quote" && block.indent.length === shared;
        const to = isQuoted ? from + block.marker.length : from;
        return { from, to, oldIndent: 0, newIndent: 0, insert: "> " };
    });
    applyMarkerEdits(view, edits);
}

/// Length of the longest leading whitespace all the lines have in common.
function sharedIndent(lines: ParsedLine[]): number {
    const [first, ...rest] = lines.map(({ block }) => block.indent);
    let length = first.length;
    for (const indent of rest) {
        while (!indent.startsWith(first.slice(0, length))) length--;
    }
    return length;
}

function markerFor(
    kind: BlockKind,
    line: BlockLine,
    nextNumber: (indent: string) => number
): string {
    if (kind === "numberedList") return `${nextNumber(line.indent)}. `;
    // Extending a to-do list over its neighbours must not untick finished items.
    if (kind === "todo") return line.checked ? "- [x] " : "- [ ] ";
    return "- ";
}

/// Counts up per indent level, restarting a nested list each time its parent
/// moves on to the next item.
function makeListNumbering(): (indent: string) => number {
    const counters = new Map<number, number>();
    return (indent) => {
        const depth = indent.length;
        for (const other of counters.keys()) {
            if (other > depth) counters.delete(other);
        }
        const next = (counters.get(depth) ?? 0) + 1;
        counters.set(depth, next);
        return next;
    };
}

interface ParsedLine {
    line: Line;
    block: BlockLine;
}

function parsedSelection(view: EditorView): ParsedLine[] {
    return selectedLines(view).map((line) => ({ line, block: parseBlockLine(line.text) }));
}

/// Toggles the block marker of every selected line: removes it when all of them
/// satisfy `isActive`, otherwise gives each the opening `replacement` returns.
function rewriteMarkers(
    view: EditorView,
    isActive: (line: BlockLine) => boolean,
    replacement: (line: BlockLine) => { indent: string; marker: string }
) {
    const parsed = parsedSelection(view);
    const withText = parsed.filter(({ line }) => line.text.trim().length > 0);
    const isRemoving = withText.length > 0 && withText.every(({ block }) => isActive(block));
    // With nothing but blank lines selected, mark them so typing can start.
    // Otherwise they would only leave empty items behind.
    const targets = withText.length === 0 ? parsed : withText;
    const edits = targets.map(({ line, block }) => {
        if (isRemoving) return markerEdit({ line, block }, block.indent, "");
        const whole = withQuotedMarker(block);
        const opening = replacement(whole);
        return markerEdit({ line, block: whole }, opening.indent, opening.marker);
    });
    applyMarkerEdits(view, edits);
}

/// Takes the marker inside a quote as part of the quote's own, so converting
/// `> - a` replaces both rather than leaving a second list marker behind.
function withQuotedMarker(block: BlockLine): BlockLine {
    if (block.kind !== "quote") return block;
    const inner = parseBlockLine(block.content);
    if (!inner.kind) return block;
    return { ...inner, indent: block.indent, marker: block.marker + inner.indent + inner.marker };
}

interface MarkerEdit {
    from: number;
    to: number;
    /// How much of the replaced and of the inserted text is indentation.
    oldIndent: number;
    newIndent: number;
    insert: string;
}

function markerEdit({ line, block }: ParsedLine, indent: string, marker: string): MarkerEdit {
    return {
        from: line.from,
        to: line.from + block.indent.length + block.marker.length,
        oldIndent: block.indent.length,
        newIndent: indent.length,
        insert: indent + marker,
    };
}

function applyMarkerEdits(view: EditorView, edits: MarkerEdit[]) {
    /// Keeps a caret on the character it was on. One that sat in or before the
    /// old marker lands after the new one, where typing continues the text.
    const mapPosition = (pos: number): number => {
        let offset = 0;
        for (const edit of edits) {
            if (pos < edit.from) break;
            if (pos <= edit.to) {
                const column = pos - edit.from;
                const staysInIndent = column < edit.oldIndent && column < edit.newIndent;
                return edit.from + offset + (staysInIndent ? column : edit.insert.length);
            }
            offset += edit.insert.length - (edit.to - edit.from);
        }
        return pos + offset;
    };

    const { anchor, head } = view.state.selection.main;
    view.dispatch({
        changes: edits.map(({ from, to, insert }): ChangeSpec => ({ from, to, insert })),
        selection: EditorSelection.single(mapPosition(anchor), mapPosition(head)),
        scrollIntoView: true,
    });
}

/// The lines the main selection covers. Selecting a whole line by triple-click
/// ends at the start of the next one, which the user doesn't mean to include.
function selectedLines(view: EditorView): Line[] {
    const { doc, selection } = view.state;
    const { from, to } = selection.main;
    const first = doc.lineAt(from).number;
    let last = doc.lineAt(to).number;
    if (last > first && doc.line(last).from === to) last--;
    const lines: Line[] = [];
    for (let n = first; n <= last; n++) lines.push(doc.line(n));
    return lines;
}

/// Ticks every to-do on the selected lines, or unticks them when all are done.
/// Returns false when there is none, so the key can fall through.
export function toggleTaskCheckbox(view: EditorView): boolean {
    const tasks = parsedSelection(view).filter(({ block }) => block.kind === "todo");
    if (tasks.length === 0) return false;
    const insert = tasks.every(({ block }) => block.checked) ? " " : "x";
    view.dispatch({
        changes: tasks.map(({ line, block }) => {
            const from = line.from + block.indent.length + block.marker.indexOf("[") + 1;
            return { from, to: from + 1, insert };
        }),
    });
    return true;
}

// MARK: - Code block

function applyCodeBlock(view: EditorView) {
    const doc = view.state.doc;
    const sel = view.state.selection.main;
    let { from, to } = sel;
    // A selection ending in a newline already stops at a line boundary.
    if (!sel.empty && doc.sliceString(to - 1, to) === "\n") to--;
    const isCaret = from === to;

    const first = doc.lineAt(from);
    const last = doc.lineAt(to);
    // Take in whitespace that would otherwise be stranded beside a fence.
    if (doc.sliceString(first.from, from).trim() === "") from = first.from;
    if (doc.sliceString(to, last.to).trim() === "") to = last.to;
    else if (isCaret) to = from;

    const content = isCaret ? "" : doc.sliceString(from, to);
    const fence = fenceFor(content);
    // Fences only count on lines of their own, so split off any text around.
    const opening = `${from > first.from ? "\n" : ""}${fence}\n`;
    const closing = `\n${fence}${to < last.to ? "\n" : ""}`;
    const contentStart = from + opening.length;
    view.dispatch({
        changes: { from, to, insert: opening + content + closing },
        selection: EditorSelection.single(contentStart, contentStart + content.length),
        scrollIntoView: true,
    });
}

/// A fence longer than any backtick run in the content, which would otherwise
/// close the block early.
function fenceFor(content: string): string {
    const longest = Math.max(0, ...(content.match(/`+/g) ?? []).map((run) => run.length));
    return "`".repeat(Math.max(3, longest + 1));
}

// MARK: - Link

function requestLinkPopover(view: EditorView, post: PostFn) {
    const state = view.state;
    const sel = state.selection.main;

    const target = sel.empty
        ? (linkTargetAt(state, sel.head, 1) ?? linkTargetAt(state, sel.head, -1))
        : null;
    // Link syntax is just text inside code, unless the code is a link's label.
    if (sel.empty && !target?.editable && isInCode(state, sel.head)) return;

    // Links don't nest: inside an existing one, offer that link instead.
    const line = state.doc.lineAt(sel.from);
    const link = findLinkAround(line.text, sel.from - line.from, sel.to - line.from);
    if (link) {
        // An image has the same shape, but isn't a link to edit or remove.
        if (/(^|[^\\])!$/.test(line.text.slice(0, link.start))) return;
        const from = line.from + link.start;
        const rect = rangeRect(view, from + 1, from + 1 + link.label.length);
        if (!rect) return;
        const url = decodeLinkDestination(link.destination);
        post({ kind: "linkInspect", url, from, to: line.from + link.end, rect });
        return;
    }

    // `<https://…>` is a link already, and brackets around it would nest.
    if (target && state.sliceDoc(target.from - 1, target.from) === "<") return;
    // A bare address goes in whole: linking one word of it would break it.
    const range = sel.empty ? (target ?? state.wordAt(sel.head)) : sel;
    // Nothing selected and no word at the caret: there is no text to link.
    if (!range) return;
    const rect = rangeRect(view, range.from, range.to);
    if (!rect) return;
    // Show which word is about to become the link.
    if (sel.empty) view.dispatch({ selection: EditorSelection.single(range.from, range.to) });
    post({ kind: "linkCreateRequest", from: range.from, to: range.to, rect });
}

function isInCode(state: EditorState, pos: number): boolean {
    const codeNodes = ["InlineCode", "FencedCode", "CodeBlock"];
    for (const side of [-1, 1] as const) {
        let node: SyntaxNode | null = syntaxTree(state).resolveInner(pos, side);
        for (; node; node = node.parent) {
            // Touching the outside of a span isn't being in it.
            const isInside = node.from < pos && pos < node.to;
            if (isInside && codeNodes.includes(node.name)) return true;
        }
    }
    return false;
}

function rangeRect(view: EditorView, from: number, to: number) {
    const start = view.coordsAtPos(from, 1);
    const end = view.coordsAtPos(to, -1);
    if (!start || !end) return null;
    const x = Math.min(start.left, end.left);
    const right = Math.max(start.right, end.right);
    const y = Math.min(start.top, end.top);
    const bottom = Math.max(start.bottom, end.bottom);
    return { x, y, width: right - x, height: bottom - y };
}

interface LinkApplyPayload {
    from: number;
    to: number;
    url: string;
}

function applyLinkPayload(view: EditorView, arg: string | null) {
    if (!arg) return;
    let parsed: LinkApplyPayload;
    try {
        parsed = JSON.parse(arg);
    } catch {
        return;
    }
    const { from, to, url } = parsed;
    if (from < 0 || to > view.state.doc.length || from >= to) return;
    const text = view.state.sliceDoc(from, to);
    // If the range is already a complete link, replace just the URL portion.
    const link = parseLink(text);
    const label = link ? link.label : text;
    const title = link?.title ? ` ${link.title}` : "";
    const insert = `[${label}](${encodeLinkDestination(url)}${title})`;
    view.dispatch({
        changes: { from, to, insert },
        // Place caret just after the closing paren so subsequent typing is
        // outside the link.
        selection: EditorSelection.single(from + insert.length),
        scrollIntoView: true,
    });
    view.focus();
}

interface LinkRemovePayload {
    from: number;
    to: number;
}

function removeLinkPayload(view: EditorView, arg: string | null) {
    if (!arg) return;
    let parsed: LinkRemovePayload;
    try {
        parsed = JSON.parse(arg);
    } catch {
        return;
    }
    const { from, to } = parsed;
    if (from < 0 || to > view.state.doc.length || from >= to) return;
    const text = view.state.sliceDoc(from, to);
    const link = parseLink(text);
    if (!link) return;
    const inner = link.label;
    view.dispatch({
        changes: { from, to, insert: inner },
        selection: EditorSelection.single(from + inner.length),
        scrollIntoView: true,
    });
    view.focus();
}
