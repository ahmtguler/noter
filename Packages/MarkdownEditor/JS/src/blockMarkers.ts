// Parsing of the block marker (heading, list, to-do, quote) that opens a line.
//
// Shared by the toolbar commands and the active-style detection so the two
// can't disagree about what a line is: a button that lights up is a button
// that toggles off. Free of CodeMirror imports so it runs in plain Node.

export type BlockKind = "heading" | "bulletList" | "numberedList" | "todo" | "quote";

export interface BlockLine {
    /// Leading whitespace; list nesting lives here.
    indent: string;
    /// Null for a plain paragraph line.
    kind: BlockKind | null;
    /// The marker including its trailing whitespace, e.g. `- [ ] `.
    marker: string;
    content: string;
    /// 1–6 for headings, otherwise 0.
    level: number;
    /// Whether a to-do is ticked.
    checked: boolean;
}

// Order matters: a to-do is also a bullet, so it has to be tried first.
const MARKERS: [BlockKind, RegExp][] = [
    ["heading", /^(#{1,6})\s+/],
    ["todo", /^[-*+]\s+\[([xX ])\](?:\s+|$)/],
    ["bulletList", /^[-*+]\s+/],
    ["numberedList", /^\d+[.)]\s+/],
    ["quote", /^>\s?/],
];

export function parseBlockLine(text: string): BlockLine {
    const indent = text.match(/^\s*/)![0];
    const body = text.slice(indent.length);
    for (const [kind, pattern] of MARKERS) {
        const match = body.match(pattern);
        if (!match) continue;
        return {
            indent,
            kind,
            marker: match[0],
            content: body.slice(match[0].length),
            level: kind === "heading" ? match[1].length : 0,
            checked: kind === "todo" && match[1] !== " ",
        };
    }
    return { indent, kind: null, marker: "", content: body, level: 0, checked: false };
}
