import { history, undo, undoDepth } from "@codemirror/commands";
import { EditorState, TransactionSpec } from "@codemirror/state";
import { EditorView } from "@codemirror/view";
import { describe, expect, it } from "vitest";

import { EditorSettings, editorStateFactory, settingsEffect } from "./editorState";

const settings: EditorSettings = {
    appearance: "light",
    fontSize: 16,
    lineWrap: true,
    spellCheck: true,
};

const createState = editorStateFactory({ extensions: [history()] });

function contentAttribute(state: EditorState, name: string): string | undefined {
    for (const source of state.facet(EditorView.contentAttributes)) {
        if (typeof source !== "function" && name in source) return source[name];
    }
    return undefined;
}

describe("editorStateFactory", () => {
    it("starts a note with nothing to undo", () => {
        const noteA = createState("note A", settings);
        const edited = noteA.update({ changes: { from: 0, insert: "x" } }).state;
        expect(undoDepth(edited)).toBe(1);

        const target = {
            state: createState("note B", settings),
            dispatch(spec: TransactionSpec) {
                this.state = this.state.update(spec).state;
            },
        };
        expect(undo(target)).toBe(false);
        expect(target.state.doc.toString()).toBe("note B");
    });

    it("puts the caret at the end", () => {
        expect(createState("one\ntwo", settings).selection.main.head).toBe(7);
        expect(createState("", settings).selection.main.head).toBe(0);
    });

    it.each([
        ["CRLF", "one\r\ntwo\r\n"],
        ["lone CR", "one\rtwo\r"],
        ["mixed", "one\r\ntwo\n"],
    ])("loads a note with %s line endings", (_name, text) => {
        const state = createState(text, settings);
        expect(state.doc.toString()).toBe("one\ntwo\n");
        expect(state.selection.main.head).toBe(state.doc.length);
    });

    it("carries the current settings into the new state", () => {
        const dark = createState("", { ...settings, appearance: "dark", spellCheck: false });
        expect(dark.facet(EditorView.darkTheme)).toBe(true);
        expect(contentAttribute(dark, "spellcheck")).toBe("false");
    });

    it("reconfigures settings without touching the document or its history", () => {
        const edited = createState("a", settings).update({ changes: { from: 1, insert: "b" } }).state;
        const next = edited.update({
            effects: settingsEffect({ ...settings, appearance: "dark", spellCheck: false }),
        }).state;
        expect(next.facet(EditorView.darkTheme)).toBe(true);
        expect(contentAttribute(next, "spellcheck")).toBe("false");
        expect(next.doc.toString()).toBe("ab");
        expect(undoDepth(next)).toBe(1);
    });
});
