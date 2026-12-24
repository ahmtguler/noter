import { describe, expect, it } from "vitest";
import { toggleTaskCheckbox } from "./commands";
import { after, testView } from "./testView";

describe("links", () => {
    function removeAll(link: string): string {
        return after(`|${link}`, "linkRemove", { from: 0, to: link.length });
    }

    // The regression: these are the links the editor writes for itself, and
    // the remove button did nothing on them.
    it("removes a link with an angle-bracketed destination", () => {
        expect(removeAll("[x](<https://e.org/a_(b)>)")).toBe("x|");
    });

    it("removes links with brackets in the text", () => {
        expect(removeAll("[a [b] c](https://e.org)")).toBe("a [b] c|");
        expect(removeAll("[a \\] c](https://e.org)")).toBe("a \\] c|");
    });

    it("leaves text that is not one whole link alone", () => {
        expect(removeAll("[a](b) and [c](d)")).toBe("|[a](b) and [c](d)");
    });

    it("replaces only the destination of an existing link", () => {
        const link = '[a [b]](<https://e.org/a_(b)> "title")';
        const arg = { from: 0, to: link.length, url: "https://new.org" };
        expect(after(`|${link}`, "linkApply", arg)).toBe('[a [b]](https://new.org "title")|');
    });

    it("wraps plain text", () => {
        const arg = { from: 4, to: 8, url: "https://e.org/a_(b)" };
        expect(after("see |here| now", "linkApply", arg)).toBe(
            "see [here](<https://e.org/a_(b)>)| now"
        );
    });
});

describe("requesting a link", () => {
    it("asks for a link over the selection", () => {
        const test = testView("a |b c| d");
        test.run("link");
        expect(test.posted).toMatchObject([{ kind: "linkCreateRequest", from: 2, to: 5 }]);
    });

    // The regression: the link button did nothing without a selection.
    it("uses and selects the word at the caret", () => {
        const test = testView("see he|re now");
        test.run("link");
        expect(test.posted).toMatchObject([{ kind: "linkCreateRequest", from: 4, to: 8 }]);
        expect(test.marked()).toBe("see |here| now");
    });

    it("does nothing where there is no word", () => {
        const test = testView("a  |  b");
        test.run("link");
        expect(test.posted).toEqual([]);
    });

    it("offers the existing link instead of nesting one inside it", () => {
        const test = testView("first\nsee [he|re](<https://e.org/a_(b)>) now");
        test.run("link");
        expect(test.posted).toMatchObject([
            { kind: "linkInspect", url: "https://e.org/a_(b)", from: 10, to: 39 },
        ]);
    });
});

describe("requesting a link where none fits", () => {
    function posts(marked: string) {
        const test = testView(marked);
        test.run("link");
        return test.posted;
    }

    it("takes a bare address whole", () => {
        expect(posts("see https://ex.com/f|oo now")).toMatchObject([
            { kind: "linkCreateRequest", from: 4, to: 22 },
        ]);
    });

    it("does nothing inside code or autolink brackets", () => {
        expect(posts("run `f|oo` now")).toEqual([]);
        expect(posts("```\nf|oo\n```")).toEqual([]);
        expect(posts("see <https://ex.com/f|oo> now")).toEqual([]);
    });

    it("still offers a link whose label is code", () => {
        expect(posts("[`f|oo`](https://e.org)")).toMatchObject([{ kind: "linkInspect", from: 0 }]);
    });

    it("leaves images alone, but not a link around one", () => {
        expect(posts("see ![a|lt](p.png) x")).toEqual([]);
        expect(posts("[![a|lt](p.png)](https://e.org)")).toMatchObject([
            { kind: "linkInspect", url: "https://e.org" },
        ]);
    });
});

describe("inline styles", () => {
    it("wraps each selected line's text, not the lines as a whole", () => {
        expect(after("|- a\n\n> 1. b |", "bold")).toBe("- |**a**\n\n> 1. **b**| ");
        expect(after("one t|wo\nthr|ee", "italic")).toBe("one t|*wo*\n*thr*|ee");
    });

    it("undoes itself, and completes a partly styled selection", () => {
        expect(after("- |**a**\n- **b**|", "bold")).toBe("- |a\n- b|");
        expect(after("|- **a**\n- b|", "bold")).toBe("- |**a**\n- **b**|");
    });

    // The regression: `**bold**` lost a star on each side.
    it("adds italic to selected bold text", () => {
        expect(after("|**bold**|", "italic")).toBe("*|**bold**|*");
        expect(after("|***both***|", "italic")).toBe("|**both**|");
        expect(after("|- **a**\n- **b**|", "italic")).toBe("- |***a***\n- ***b***|");
    });
});

describe("headings", () => {
    // The regression: the new caret position came out negative and CodeMirror
    // threw, so the button did nothing.
    it("turns off with the caret at the line start", () => {
        expect(after("|# Title", "heading", "1")).toBe("|Title");
        expect(after("#| Title", "heading", "1")).toBe("|Title");
    });

    it("keeps the caret in place in the text", () => {
        expect(after("Ti|tle", "heading", "2")).toBe("## Ti|tle");
        expect(after("## Ti|tle", "heading", "2")).toBe("Ti|tle");
        expect(after("## Ti|tle", "heading", "1")).toBe("# Ti|tle");
    });

    it("applies to every selected line but skips blank ones", () => {
        expect(after("|one\n\n- two|", "heading", "1")).toBe("# |one\n\n# two|");
        expect(after("|# one\n\n# two|", "heading", "1")).toBe("|one\n\ntwo|");
    });

    // Triple-click selects through the line break.
    it("leaves the line after a whole-line selection alone", () => {
        expect(after("|one\n|two", "heading", "1")).toBe("# |one\n|two");
    });

    it("starts one on an empty line", () => {
        expect(after("|", "heading", "3")).toBe("### |");
    });

    it("drops the indentation of a list item", () => {
        expect(after("    - it|em", "heading", "1")).toBe("# it|em");
    });
});

describe("lists, quotes and to-dos", () => {
    it("keeps the indentation when adding a marker", () => {
        expect(after("  it|em", "bulletList")).toBe("  - it|em");
        expect(after("\tit|em", "quote")).toBe("\t> it|em");
    });

    // The regression: this gave "- [ ]   - item".
    it("converts an indented marker in place", () => {
        expect(after("  - it|em", "todo")).toBe("  - [ ] it|em");
        expect(after("  - [x] it|em", "numberedList")).toBe("  1. it|em");
        expect(after("  > it|em", "bulletList")).toBe("  - it|em");
    });

    it("removes an indented marker", () => {
        expect(after("  - [x] it|em", "todo")).toBe("  it|em");
        expect(after("  > it|em", "quote")).toBe("  it|em");
    });

    it.each([
        ["bulletList", "* it|em"],
        ["bulletList", "+ it|em"],
        ["numberedList", "7. it|em"],
        ["numberedList", "12. it|em"],
    ])("turns %s off for %j", (command, line) => {
        expect(after(line, command)).toBe("it|em");
    });

    // A to-do is a bullet syntactically, so this used to leave "[ ] item".
    it("turns a to-do into a bullet instead of toggling off", () => {
        expect(after("- [ ] it|em", "bulletList")).toBe("- it|em");
        expect(after("|- [ ] a\n- b|", "bulletList")).toBe("- |a\n- b|");
    });

    it("keeps finished to-dos ticked when extending the list", () => {
        expect(after("|- [x] a\nb|", "todo")).toBe("- [x] |a\n- [ ] b|");
    });

    it("keeps the caret after the marker on an empty line", () => {
        expect(after("a\n|", "todo")).toBe("a\n- [ ] |");
        expect(after("- |", "bulletList")).toBe("|");
    });

    it("skips blank lines in a list but not in a quote", () => {
        expect(after("|a\n\nb|", "bulletList")).toBe("- |a\n\n- b|");
        expect(after("|a\n\nb|", "quote")).toBe("> |a\n> \n> b|");
        expect(after("|> a\n>\n> b|", "quote")).toBe("|a\n\nb|");
    });

    it("keeps a backwards selection backwards", () => {
        const test = testView("|a\nb|");
        test.view.dispatch({ selection: { anchor: 3, head: 0 } });
        test.run("bulletList");
        expect(test.view.state.selection.main).toMatchObject({ anchor: 7, head: 2 });
    });
});

describe("quotes around other blocks", () => {
    it("converts a list inside a quote instead of nesting another", () => {
        expect(after("|> - a\n> - b|", "bulletList")).toBe("- |a\n- b|");
        expect(after("> 1. |a", "numberedList")).toBe("1. |a");
        expect(after("> - [x] |a", "todo")).toBe("- [x] |a");
    });

    // The regression: the marker went after each line's own indentation, which
    // left that indentation outside the quote.
    it("keeps indentation inside the quote", () => {
        expect(after("|```\nif x:\n    y()\n```|", "quote")).toBe(
            "> |```\n> if x:\n>     y()\n> ```|"
        );
        expect(after("|- a\n\t- b|", "quote")).toBe("> |- a\n> \t- b|");
        expect(after("|> - a\n> \t- b|", "quote")).toBe("|- a\n\t- b|");
    });

    it("doesn't quote a quoted line twice", () => {
        expect(after("|> a\nb|", "quote")).toBe("> |a\n> b|");
    });
});

describe("numbering", () => {
    it("counts up over the selected lines", () => {
        expect(after("|a\nb\nc|", "numberedList")).toBe("1. |a\n2. b\n3. c|");
        expect(after("|a\n\n- b|", "numberedList")).toBe("1. |a\n\n2. b|");
    });

    it("numbers nested lists on their own", () => {
        expect(after("|- a\n  - b\n  - c\n- d\n  - e|", "numberedList")).toBe(
            "1. |a\n  1. b\n  2. c\n2. d\n  1. e|"
        );
    });

    it("turns off a sequence", () => {
        expect(after("|1. a\n2. b\n10. c|", "numberedList")).toBe("|a\nb\nc|");
    });
});

describe("ticking to-dos", () => {
    function toggled(marked: string): string | false {
        const test = testView(marked);
        return toggleTaskCheckbox(test.view) && test.marked();
    }

    it("toggles the task on the caret's line", () => {
        expect(toggled("  - [ ] ta|sk")).toBe("  - [x] ta|sk");
        expect(toggled("* [X] ta|sk")).toBe("* [ ] ta|sk");
    });

    it("ticks a mixed selection, then unticks it", () => {
        expect(toggled("|- [x] a\nplain\n- [ ] b|")).toBe("|- [x] a\nplain\n- [x] b|");
        expect(toggled("|- [x] a\nplain\n- [x] b|")).toBe("|- [ ] a\nplain\n- [ ] b|");
    });

    it("reports nothing to do without a task", () => {
        expect(toggled("- ite|m")).toBe(false);
    });
});

describe("code blocks", () => {
    it("opens one on an empty line", () => {
        expect(after("|", "codeBlock")).toBe("```\n|\n```");
        expect(after("a\n  |\nb", "codeBlock")).toBe("a\n```\n|\n```\nb");
    });

    // The regression: "hello```" is not a fence.
    it("puts the fences on their own lines without a selection", () => {
        expect(after("hello|", "codeBlock")).toBe("hello\n```\n|\n```");
        expect(after("|hello", "codeBlock")).toBe("```\n|\n```\nhello");
        expect(after("one|two", "codeBlock")).toBe("one\n```\n|\n```\ntwo");
    });

    it("puts the fences on their own lines around a selection", () => {
        expect(after("|code|", "codeBlock")).toBe("```\n|code|\n```");
        expect(after("run |code| now", "codeBlock")).toBe("run \n```\n|code|\n```\n now");
    });

    it("keeps the indentation of selected code inside the block", () => {
        expect(after("  |if x:\n    y|", "codeBlock")).toBe("```\n|  if x:\n    y|\n```");
    });

    it("adds no blank line for a whole-line selection", () => {
        expect(after("|code\n|next", "codeBlock")).toBe("```\n|code|\n```\nnext");
    });

    it("outgrows a fence in the selection", () => {
        expect(after("|```\ncode\n```|", "codeBlock")).toBe("````\n|```\ncode\n```|\n````");
    });
});
