import { markdown, markdownLanguage } from "@codemirror/lang-markdown";
import { ensureSyntaxTree } from "@codemirror/language";
import { EditorState } from "@codemirror/state";
import { describe, expect, it } from "vitest";

import { BulletWidget, CheckboxWidget, computeDecorations } from "./decorations";

function parse(doc: string): EditorState {
    const state = EditorState.create({
        doc,
        extensions: markdown({ base: markdownLanguage }),
    });
    ensureSyntaxTree(state, doc.length, 5000);
    return state;
}

interface Found {
    from: number;
    to: number;
    className?: string;
    widget?: unknown;
}

function decorate(doc: string, ranges = [{ from: 0, to: doc.length }]): Found[] {
    const found: Found[] = [];
    computeDecorations(parse(doc), ranges).between(0, doc.length, (from, to, value) => {
        found.push({ from, to, className: value.spec.class, widget: value.spec.widget });
    });
    return found;
}

/// The note as the user reads it: hidden syntax gone, widgets drawn as text.
function rendered(doc: string): string {
    let out = "";
    let pos = 0;
    for (const { from, to, className, widget } of decorate(doc)) {
        if (className) continue;
        out += doc.slice(pos, from);
        if (widget instanceof BulletWidget) out += "•";
        if (widget instanceof CheckboxWidget) out += widget.checked ? "☑" : "☐";
        pos = to;
    }
    return out + doc.slice(pos);
}

/// The text carrying a class, in document order.
function marked(doc: string, className: string): string[] {
    return decorate(doc)
        .filter((deco) => deco.className === className)
        .map((deco) => doc.slice(deco.from, deco.to));
}

describe("inline syntax", () => {
    it.each([
        ["a **b** *c* ~~d~~ `e`", "a b c d e"],
        ["# Title", "Title"],
        ["# Title #", "Title "],
        ["#", "#"],
        ["> quote", "quote"],
        ["> # Title", "Title"],
        ["> > nested", "nested"],
        ["- item", "• item"],
        ["- [ ] open", "☐open"],
        ["- [x] done", "☑done"],
        ["an <u>underlined</u> word", "an underlined word"],
    ])("renders %j as %j", (doc, expected) => {
        expect(rendered(doc)).toBe(expected);
    });

    it("leaves code as it was typed", () => {
        expect(rendered("```\n- [ ] x\n<u>y</u>\n```")).toBe("\n- [ ] x\n<u>y</u>\n");
        expect(rendered("`<u>y</u>`")).toBe("<u>y</u>");
    });

    it("puts the code pill on the text between the backticks", () => {
        expect(marked("a `b` ``c`d``", "cm-inline-code")).toEqual(["b", "c`d"]);
        expect(marked("```\ncode\n```", "cm-inline-code")).toEqual([]);
    });

    it("strikes the text of a completed task only", () => {
        expect(marked("- [x] done\n- [ ] open", "cm-task-done")).toEqual(["done"]);
        expect(marked("- [x] ", "cm-task-done")).toEqual([]);
    });
});

describe("blocks", () => {
    /// The classes of each line, with the nesting depth of quotes appended.
    function lines(doc: string, ranges = [{ from: 0, to: doc.length }]): string[] {
        const state = parse(doc);
        const styles: string[] = Array(state.doc.lines).fill("");
        computeDecorations(state, ranges).between(0, doc.length, (from, _to, value) => {
            const { class: className, attributes } = value.spec;
            if (!/^cm-(quote|code)-line/.test(className ?? "")) return;
            const depth = attributes?.style.match(/\d+/)?.[0] ?? "";
            styles[state.doc.lineAt(from).number - 1] = className.replaceAll("cm-", "") + depth;
        });
        return styles;
    }

    it("draws a bar along every line of a quote", () => {
        expect(lines("a\n\n> b\nlazy\n> > c\n\nd")).toEqual([
            "",
            "",
            "quote-line1",
            "quote-line1",
            "quote-line2",
            "",
            "",
        ]);
    });

    it("gives a fenced block one background from fence to fence", () => {
        expect(lines("a\n```js\nb\n\n```\nc")).toEqual([
            "",
            "code-line code-first code-fence",
            "code-line",
            "code-line",
            "code-line code-last code-fence",
            "",
        ]);
        expect(rendered("```js\nb\n```")).toBe("js\nb\n");
    });

    it("shows the fence until the block is closed", () => {
        expect(rendered("```\nb")).toBe("```\nb");
        expect(lines("```")).toEqual(["code-line code-first code-last"]);
    });

    it("styles a quoted code block as both", () => {
        expect(lines("> ```\n> a\n> ```")[1]).toBe("quote-line code-line1");
    });

    it("styles only the lines in range, without inventing block ends", () => {
        const doc = "```\na\nb\nc\n```";
        expect(lines(doc, [{ from: 6, to: 7 }])).toEqual(["", "", "code-line", "", ""]);
    });
});

describe("links", () => {
    it.each([
        ["[text](https://a.com)", "text"],
        ['[text](https://a.com "title") tail', "text tail"],
        ["[https://a.com](https://b.com)", "https://a.com"],
        ["![alt](photo.png)", "alt"],
        ["[![alt](badge.svg)](https://a.com)", "alt"],
    ])("shows only the label of %j", (doc, expected) => {
        expect(rendered(doc)).toBe(expected);
    });

    it.each(["see https://example.com ok", "www.example.com", "me@example.com"])(
        "keeps the bare address %j visible",
        (doc) => {
            expect(rendered(doc)).toBe(doc);
        }
    );

    it("drops only the brackets of an angle autolink", () => {
        expect(rendered("<https://example.com>")).toBe("https://example.com");
    });

    it.each([
        "[TODO] x",
        "[[Wiki]]",
        "[text][ref]",
        "[TODO https://a.com]",
        '[ref]: https://a.com "title"',
        "![](photo.png)",
        "[](https://a.com)",
        "[ ](https://a.com)",
    ])("leaves %j readable in full", (doc) => {
        expect(rendered(doc)).toBe(doc);
    });

    it("hides a destination that continues on the next line", () => {
        expect(rendered('[a](b "t\nu") tail')).toBe("a\n tail");
    });

    it.each([
        ["[text](https://a.com)", ["text"]],
        ["see https://a.com or <https://b.com>", ["https://a.com", "https://b.com"]],
        ["[TODO https://a.com]", ["https://a.com"]],
        ["[ref]: https://a.com", ["https://a.com"]],
        ["[](https://a.com)", ["https://a.com"]],
        ["[https://a.com](https://b.com)", ["https://a.com"]],
        ["[TODO] and [[Wiki]]", []],
        ["![alt](https://a.com/photo.png)", []],
        ["![](https://a.com/photo.png)", []],
    ])("makes the right part of %j clickable", (doc, expected) => {
        expect(marked(doc, "cm-link-target")).toEqual(expected);
    });
});

describe("ranges", () => {
    it("decorates a node that spans two ranges once", () => {
        const doc = "[text](https://a.com)";
        const split = decorate(doc, [
            { from: 0, to: 3 },
            { from: 4, to: doc.length },
        ]);
        expect(split).toEqual(decorate(doc));
    });

    it("leaves lines outside the ranges alone", () => {
        const doc = "- [ ] a\n- [ ] b";
        expect(decorate(doc, [{ from: 0, to: 7 }])).toHaveLength(1);
    });
});
