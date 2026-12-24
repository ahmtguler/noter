import { describe, expect, it } from "vitest";
import { after } from "./testView";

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
