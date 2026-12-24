// Bootstraps a CodeMirror 6 editor in markdown mode and exposes a
// minimal `window.bridge` API for the Swift side to call.

import { EditorState } from "@codemirror/state";
import {
    EditorView,
    keymap,
    drawSelection,
    rectangularSelection,
    crosshairCursor,
    highlightActiveLine,
    placeholder,
} from "@codemirror/view";
import { indentOnInput, bracketMatching } from "@codemirror/language";
import { defaultKeymap, history, historyKeymap, indentWithTab } from "@codemirror/commands";
import { markdown, markdownLanguage } from "@codemirror/lang-markdown";

import { applyCommand } from "./commands";
import { detectActiveStyles } from "./detectStyles";
import { formattingKeymap } from "./formattingKeymap";
import { EditorSettings, editorStateFactory, settingsEffect } from "./editorState";
import { todoBracketAutoComplete } from "./inputHandlers";
import { livePreviewPlugin, taskCheckboxClickHandler } from "./livePreview";
import { makeLinkInteractions } from "./linkInteractions";
import { EditorAppearance } from "./theme";

declare global {
    interface Window {
        bridge: BridgeAPI;
        webkit?: {
            messageHandlers: {
                editor: {
                    postMessage: (msg: unknown) => void;
                };
            };
        };
    }
}

interface BridgeAPI {
    /// `generation` numbers the document. It is echoed back with every message
    /// so the host can discard ones about a document it has since replaced.
    setText: (text: string, generation: number) => void;
    exec: (command: string, arg: string | null) => void;
    applyConfig: (config: EditorConfig) => void;
    setCursorSuppressed: (suppressed: boolean) => void;
}

export interface EditorConfig {
    theme: "system" | "light" | "dark";
    fontSize: number;
    spellCheck: boolean;
    lineWrap: boolean;
}

function postToSwift(message: object) {
    try {
        window.webkit?.messageHandlers.editor.postMessage(
            JSON.stringify({ ...message, generation })
        );
    } catch (err) {
        console.error("[markdown-editor] failed to post message", err);
    }
}

let view: EditorView | null = null;
// 0 until the host loads its first document.
let generation = 0;

function bootstrap() {
    const root = document.getElementById("editor-root");
    if (!root) {
        console.error("[markdown-editor] missing #editor-root");
        return;
    }

    // The settings every note is loaded with. Kept outside the view because
    // each load starts from a new state that has to be given them again.
    let settings: EditorSettings = {
        appearance: systemAppearance(),
        fontSize: 16,
        lineWrap: true,
        spellCheck: true,
    };

    const updateListener = EditorView.updateListener.of((update) => {
        if (update.docChanged) {
            postToSwift({ kind: "textChanged", text: update.state.doc.toString() });
        }
        if (update.selectionSet || update.docChanged || update.focusChanged) {
            postActiveStyles(update.state);
        }
    });

    const createState = editorStateFactory({
        extensions: [
            history(),
            drawSelection(),
            rectangularSelection(),
            crosshairCursor(),
            highlightActiveLine(),
            indentOnInput(),
            bracketMatching(),
            placeholder("Start writing…"),
            markdown({ base: markdownLanguage, codeLanguages: [], addKeymap: true }),
            // No defaultHighlightStyle — its heading underline doesn't fit
            // the live-preview look. The custom theme handles all colour /
            // weight rules we need.
            livePreviewPlugin,
            taskCheckboxClickHandler,
            makeLinkInteractions(postToSwift),
            todoBracketAutoComplete,
            formattingKeymap(postToSwift),
            keymap.of([...defaultKeymap, ...historyKeymap, indentWithTab]),
            updateListener,
        ],
    });

    view = new EditorView({
        state: createState("", settings),
        parent: root,
    });

    window.bridge = {
        setText(text: string, nextGeneration: number) {
            if (!view) return;
            generation = nextGeneration;
            // A new state rather than a change to the current one, so the note
            // starts with its own undo history. Update listeners don't run for
            // setState: no textChanged goes out, so opening a note never
            // rewrites its file, but the toolbar has to be told by hand.
            view.setState(createState(text, settings));
            postActiveStyles(view.state);
            // The scroll element outlives the state, so without this a note
            // opens at whatever offset the previous one was left at.
            view.scrollDOM.scrollTop = 0;
            // Loading a note means we just entered the note view — focus the
            // editor so keystrokes land without a click first.
            view.focus();
        },
        exec(command: string, arg: string | null) {
            if (!view) return;
            applyCommand(view, command, arg, postToSwift);
            view.focus();
        },
        applyConfig(config: EditorConfig) {
            if (!view) return;
            settings = {
                appearance: config.theme === "system" ? systemAppearance() : config.theme,
                fontSize: config.fontSize,
                lineWrap: config.lineWrap,
                spellCheck: config.spellCheck,
            };
            view.dispatch({ effects: settingsEffect(settings) });
        },
        setCursorSuppressed(suppressed: boolean) {
            // Toggle a class the CSS turns into `cursor: default !important`
            // on the whole document. Deliberately does NOT call view.focus()
            // (unlike exec) — an overlay's search field owns first responder
            // while this is on, and stealing it would break typing there.
            document.documentElement.classList.toggle("noter-cursor-suppressed", suppressed);
        },
    };

    postToSwift({ kind: "ready" });
}

function postActiveStyles(state: EditorState) {
    postToSwift({ kind: "selectionChanged", styles: detectActiveStyles(state) });
}

function systemAppearance(): EditorAppearance {
    return window.matchMedia?.("(prefers-color-scheme: dark)").matches ? "dark" : "light";
}

if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", bootstrap);
} else {
    bootstrap();
}
