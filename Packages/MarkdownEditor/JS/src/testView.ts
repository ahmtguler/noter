// A stand-in for EditorView in tests. `@codemirror/state` is a pure data model,
// so commands can run against a real EditorState in plain Node, without a DOM.

import { EditorState, Transaction, TransactionSpec } from "@codemirror/state";
import { markdown, markdownLanguage } from "@codemirror/lang-markdown";
import { EditorView } from "@codemirror/view";
import { applyCommand } from "./commands";

export interface TestView {
    view: EditorView;
    posted: Record<string, unknown>[];
    run: (command: string, arg?: string | object) => void;
    /// The document with the selection drawn in, in the notation of `testView`.
    marked: () => string;
}

/// Builds a view from text in which `|` marks the caret, or a pair of them the
/// selection.
export function testView(marked: string): TestView {
    const [before, selected, after] = marked.split("|");
    const isRange = after !== undefined;
    const doc = marked.split("|").join("");
    const anchor = before.length;
    const head = isRange ? anchor + selected.length : anchor;

    const fake = {
        state: EditorState.create({
            doc,
            selection: { anchor, head },
            extensions: markdown({ base: markdownLanguage }),
        }),
        focus() {},
        // An arrow function, because CodeMirror's own commands detach it from
        // the view, and they pass a finished transaction rather than a spec.
        dispatch: (change: Transaction | TransactionSpec) => {
            const isFinished = change instanceof Transaction;
            fake.state = isFinished ? change.state : fake.state.update(change).state;
        },
        // One unit per character is enough geometry to tell ranges apart.
        coordsAtPos: (pos: number) => ({ left: pos, right: pos, top: 0, bottom: 10 }),
    };
    const view = fake as unknown as EditorView;
    const posted: Record<string, unknown>[] = [];

    return {
        view,
        posted,
        run(command, arg) {
            const encoded = typeof arg === "object" ? JSON.stringify(arg) : (arg ?? null);
            applyCommand(view, command, encoded, (msg) => posted.push({ ...msg }));
        },
        marked() {
            const { from, to, empty } = fake.state.selection.main;
            const text = fake.state.doc.toString();
            const middle = empty ? "" : `${text.slice(from, to)}|`;
            return `${text.slice(0, from)}|${middle}${text.slice(to)}`;
        },
    };
}

/// Runs one command and returns the resulting document with its selection.
export function after(marked: string, command: string, arg?: string | object): string {
    const test = testView(marked);
    test.run(command, arg);
    return test.marked();
}
