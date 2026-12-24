import { describe, expect, it } from "vitest";
import { parseBlockLine } from "./blockMarkers";

describe("parseBlockLine", () => {
    it("splits a line into indent, marker and content", () => {
        expect(parseBlockLine("  - [x] done")).toEqual({
            indent: "  ",
            kind: "todo",
            marker: "- [x] ",
            content: "done",
            level: 0,
            checked: true,
        });
    });

    it.each([
        ["## Title", "heading"],
        ["* item", "bulletList"],
        ["+ item", "bulletList"],
        ["12. item", "numberedList"],
        ["3) item", "numberedList"],
        ["> quoted", "quote"],
        [">", "quote"],
        ["- [ ]", "todo"],
        ["plain", null],
        ["#tag", null],
        ["-dash", null],
        ["1.5 litres", null],
        ["", null],
    ])("reads %j as %s", (text, kind) => {
        expect(parseBlockLine(text).kind).toBe(kind);
    });
});
