import { describe, expect, it, vi } from "vitest";

// CodeMirror reads the platform once, on import, to choose between ⌘ and Ctrl.
// Pin it so the shortcuts are tested as on macOS wherever the tests run.
vi.hoisted(() => {
    vi.stubGlobal("navigator", {
        platform: "MacIntel",
        userAgent: "",
        vendor: "Apple Computer, Inc.",
        maxTouchPoints: 0,
    });
});

import { EditorState } from "@codemirror/state";
import { EditorView, keymap, runScopeHandlers } from "@codemirror/view";
import { defaultKeymap, historyKeymap } from "@codemirror/commands";
import { formattingKeymap } from "./formattingKeymap";
import { testView } from "./testView";

/// Presses a key through CodeMirror's real key resolution, with the default
/// keymaps installed ahead of ours to prove the precedence holds.
function press(marked: string, key: string, keyCode: number, mods: string, code = "") {
    const test = testView(marked);
    const { doc, selection } = test.view.state;
    const view = test.view as unknown as { state: EditorState };
    view.state = EditorState.create({
        doc,
        selection,
        extensions: [
            keymap.of([...defaultKeymap, ...historyKeymap]),
            formattingKeymap((msg) => test.posted.push({ ...msg })),
        ],
    });
    const event = {
        key,
        keyCode,
        code,
        metaKey: mods.includes("⌘"),
        shiftKey: mods.includes("⇧"),
        altKey: mods.includes("⌥"),
        ctrlKey: false,
    } as KeyboardEvent;
    const handled = runScopeHandlers(view as EditorView, event, "editor");
    return { handled, text: test.marked(), posted: test.posted };
}

describe("formatting shortcuts", () => {
    it.each([
        ["⌘", "b", 66, "**|word|**"],
        ["⌘", "i", 73, "*|word|*"],
        ["⌘", "u", 85, "<u>|word|</u>"],
        ["⌘", "e", 69, "`|word|`"],
        ["⇧⌘", "x", 88, "~~|word|~~"],
        ["⇧⌘", "t", 84, "- [ ] |word|"],
        // Letters fall back to the US key on a non-Latin layout.
        ["⌘", "и", 66, "**|word|**"],
    ])("%s with %j", (mods, key, keyCode, expected) => {
        expect(press("|word|", key, keyCode, mods)).toMatchObject({
            handled: true,
            text: expected,
        });
    });

    // `key` and `keyCode` are what WebKit reports for these keys on each layout.
    it.each([
        ["US", "⇧⌘", "Digit7", "7", 55, "1. |word|"],
        ["German", "⇧⌘", "Digit7", "7", 191, "1. |word|"],
        ["Russian", "⇧⌘", "Digit7", "&", 190, "1. |word|"],
        ["US", "⇧⌘", "Digit8", "8", 56, "- |word|"],
        ["Russian", "⇧⌘", "Digit8", "*", 186, "- |word|"],
        ["US", "⌥⌘", "Digit1", "¡", 49, "# |word|"],
        ["US", "⌥⌘", "Digit2", "™", 50, "## |word|"],
        ["US", "⌥⌘", "Digit3", "£", 51, "### |word|"],
        ["French", "⌥⌘", "Digit3", "“", 222, "### |word|"],
    ])("on a %s layout, %s%s", (_layout, mods, code, key, keyCode, expected) => {
        expect(press("|word|", key, keyCode, mods, code)).toMatchObject({
            handled: true,
            text: expected,
        });
    });

    it("leaves digits with other modifiers alone", () => {
        for (const mods of ["", "⇧", "⌥", "⌘", "⌥⇧⌘"]) {
            expect(press("|word|", "1", 49, mods, "Digit1").handled).toBe(false);
            expect(press("|word|", "7", 55, mods, "Digit7").handled).toBe(false);
        }
    });

    it("asks for a link with ⇧⌘K", () => {
        const { posted } = press("|word|", "k", 75, "⇧⌘");
        expect(posted).toMatchObject([{ kind: "linkCreateRequest", from: 0, to: 4 }]);
    });

    // The default keymap deletes the line on ⇧⌘K.
    it("never falls through to deleting the line", () => {
        expect(press("a  |  b", "k", 75, "⇧⌘")).toMatchObject({
            handled: true,
            text: "a  |  b",
        });
    });

    it("ticks a to-do with ⌘Enter, and otherwise opens a line below", () => {
        expect(press("- [ ] a|", "Enter", 13, "⌘").text).toBe("- [x] a|");
        expect(press("pla|in", "Enter", 13, "⌘").text).toBe("plain\n|");
    });
});
