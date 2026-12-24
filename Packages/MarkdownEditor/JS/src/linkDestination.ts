// Parsing of inline Markdown links, and encoding and decoding of their
// destinations.
//
// Deliberately free of CodeMirror imports so it can be unit-tested in plain
// Node without a DOM.

/**
 * Renders a URL as a Markdown link destination, wrapping it in angle brackets
 * when a bare one would not survive a round trip.
 *
 * An unescaped ")" terminates the destination early, so confirming the link
 * popover with a URL like `https://en.wikipedia.org/wiki/Cat_(disambiguation)`
 * wrote a link that stopped at the first ")" and dumped the remainder into the
 * note as plain text — silently corrupting the document. Wikipedia
 * disambiguation pages, Jira and Confluence links, and plenty of query strings
 * all hit it; spaces break it the same way. CommonMark's angle-bracket form
 * covers both, and inside it only "<" and ">" still need escaping.
 */
export function encodeLinkDestination(url: string): string {
    if (url.startsWith("<") && url.endsWith(">")) return url;
    if (!/[()\s<>]/.test(url)) return url;
    return `<${url.replace(/[<>]/g, (character) => `\\${character}`)}>`;
}

/**
 * Unwraps an angle-bracketed destination back to a plain URL.
 *
 * The syntax tree's URL node spans the brackets, so without this the host
 * would be handed `<https://…>` and fail to open it — breaking exactly the
 * links the editor writes for itself.
 */
export function decodeLinkDestination(raw: string): string {
    if (raw.startsWith("<") && raw.endsWith(">")) {
        return raw.slice(1, -1).replace(/\\([<>])/g, "$1");
    }
    return raw;
}

export interface ParsedLink {
    /// Everything between the outer square brackets, verbatim.
    label: string;
    /// The destination as written, angle brackets included.
    destination: string;
    /// The optional title with its quotes, or "" when there is none.
    title: string;
    /// Offset just past the closing parenthesis.
    end: number;
}

// An angle-bracketed destination may hold anything but an unescaped bracket or
// a newline. A bare one ends at whitespace or at its closing parenthesis.
const ANGLE_DESTINATION = /<(?:\\.|[^<>\n\\])*>/y;
const TITLE = /"(?:\\[^]|[^"\\])*"|'(?:\\[^]|[^'\\])*'|\((?:\\[^]|[^()\\])*\)/y;
const WHITESPACE = /\s*/y;
const BACKTICKS = /`+/y;

/**
 * Parses the inline link that starts at `start`, or returns null.
 *
 * A scanner rather than a regex because brackets in the label and parentheses
 * in a bare destination may nest, which is exactly what the regexes this
 * replaced got wrong.
 */
export function parseLinkAt(text: string, start: number): ParsedLink | null {
    if (text[start] !== "[") return null;
    const labelEnd = scanBalanced(text, start + 1, "[", "]", false);
    if (labelEnd < 0 || text[labelEnd + 1] !== "(") return null;

    let pos = labelEnd + 2;
    pos += matchAt(WHITESPACE, text, pos).length;
    let destination = matchAt(ANGLE_DESTINATION, text, pos);
    if (!destination) {
        const bareEnd = scanBalanced(text, pos, "(", ")", true);
        if (bareEnd < 0) return null;
        destination = text.slice(pos, bareEnd);
    }
    pos += destination.length;

    const gap = matchAt(WHITESPACE, text, pos).length;
    pos += gap;
    const title = gap > 0 ? matchAt(TITLE, text, pos) : "";
    pos += title.length;
    pos += matchAt(WHITESPACE, text, pos).length;
    if (text[pos] !== ")") return null;

    return { label: text.slice(start + 1, labelEnd), destination, title, end: pos + 1 };
}

/**
 * Returns the offset of the first unmatched `close`, or of the first space when
 * `stopAtSpace` is set. Returns -1 when the text runs out first.
 */
function scanBalanced(
    text: string,
    start: number,
    open: string,
    close: string,
    stopAtSpace: boolean
): number {
    let depth = 0;
    for (let i = start; i < text.length; i++) {
        const character = text[i];
        if (character === "\\") i++;
        else if (character === "`" && !stopAtSpace) i = codeSpanEnd(text, i) - 1;
        else if (character === open) depth++;
        else if (character === close && depth-- === 0) return i;
        else if (stopAtSpace && /\s/.test(character)) return i;
    }
    return -1;
}

/**
 * Returns the offset just past the code span opening at `start`, in which
 * brackets are plain text. Backticks without a match only skip themselves.
 */
function codeSpanEnd(text: string, start: number): number {
    const fence = matchAt(BACKTICKS, text, start);
    for (const { 0: run, index } of text.slice(start + fence.length).matchAll(/`+/g)) {
        if (run === fence) return start + fence.length + index + run.length;
    }
    return start + fence.length;
}

/** Runs a sticky regex at `pos` and returns what it matched, or "". */
function matchAt(pattern: RegExp, text: string, pos: number): string {
    pattern.lastIndex = pos;
    return pattern.exec(text)?.[0] ?? "";
}

/** Parses `text` when it is one complete link and nothing else. */
export function parseLink(text: string): ParsedLink | null {
    const link = parseLinkAt(text, 0);
    return link && link.end === text.length ? link : null;
}

/** Finds the link in `text` that encloses the range, if any. */
export function findLinkAround(
    text: string,
    from: number,
    to: number
): (ParsedLink & { start: number }) | null {
    let start = text.indexOf("[");
    while (start >= 0 && start <= from) {
        const link = parseLinkAt(text, start);
        if (link && to <= link.end) return { ...link, start };
        // Skip a link that ends too early as a whole; a bracket that opens no
        // link may still have one inside it.
        start = text.indexOf("[", link ? link.end : start + 1);
    }
    return null;
}
