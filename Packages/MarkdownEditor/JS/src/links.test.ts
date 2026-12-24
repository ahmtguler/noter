import { markdown, markdownLanguage } from "@codemirror/lang-markdown";
import { EditorState } from "@codemirror/state";
import { describe, expect, it } from "vitest";

import { linkTargetAt } from "./links";

/// Resolves the link at the "|" in `source`, the way a click there would.
function targetAt(source: string) {
    const pos = source.indexOf("|");
    const state = EditorState.create({
        doc: source.replace("|", ""),
        extensions: markdown({ base: markdownLanguage }),
    });
    return linkTargetAt(state, pos);
}

describe("linkTargetAt", () => {
    it("describes an inline link", () => {
        expect(targetAt("a [|text](https://a.com)")).toEqual({
            from: 2,
            to: 23,
            url: "https://a.com",
            visible: { from: 3, to: 7 },
            editable: true,
        });
    });

    it.each([
        ["[|https://a.com](https://b.com)", "https://b.com"],
        ["[|**bold**](https://a.com)", "https://a.com"],
        ["[|x](<https://a.com/b (c)>)", "https://a.com/b (c)"],
        ["[![|alt](badge.svg)](https://a.com)", "https://a.com"],
        ["[](|https://a.com)", "https://a.com"],
    ])("opens the destination of %j", (source, url) => {
        expect(targetAt(source)?.url).toBe(url);
    });

    // The popover rewrites `[text](url)`, so it must not be offered for these.
    it.each([
        ["see |https://a.com", "https://a.com"],
        ["<|https://a.com>", "https://a.com"],
        ["|www.a.com", "www.a.com"],
        ["|me@a.com", "me@a.com"],
        ["[r]: |https://a.com", "https://a.com"],
    ])("opens the bare address in %j without making it editable", (source, url) => {
        expect(targetAt(source)).toMatchObject({ url, editable: false });
    });

    it.each(["[|TODO] x", "[[|Wiki]]", "![|alt](photo.png)", "![](|photo.png)", "pl|ain"])(
        "finds nothing to open in %j",
        (source) => {
            expect(targetAt(source)).toBeNull();
        }
    );
});
