// Builds the EditorState a note is loaded into.
//
// Every note gets a state of its own. Loading one as an ordinary change to a
// shared document made the load itself undoable, so ⌘Z in a freshly opened note
// brought back the previous note's text — which autosave then wrote to disk.

import { Compartment, EditorState, Extension, StateEffect, Text } from "@codemirror/state";
import { EditorView } from "@codemirror/view";

import { buildTheme, EditorAppearance } from "./theme";

export interface EditorSettings {
    appearance: EditorAppearance;
    fontSize: number;
    lineWrap: boolean;
    spellCheck: boolean;
}

const settingsCompartment = new Compartment();

/// Returns a function that creates a pristine state — empty history, caret at
/// the end — for `text`, carrying `extensions` and the given settings.
export function editorStateFactory(config: { extensions: Extension }) {
    return (text: string, settings: EditorSettings): EditorState => {
        // CodeMirror stores line breaks as one character whatever the file
        // used, so positions must come from the parsed document: in a CRLF note
        // `text.length` points past its end, which throws.
        const doc = Text.of(text.split(/\r\n?|\n/));
        return EditorState.create({
            doc,
            // Caret at the end so the user can carry on typing right away.
            selection: { anchor: doc.length },
            extensions: [
                config.extensions,
                settingsCompartment.of(settingsExtension(settings)),
            ],
        });
    };
}

/// Applies changed settings to a live editor without touching its document.
export function settingsEffect(settings: EditorSettings): StateEffect<unknown> {
    return settingsCompartment.reconfigure(settingsExtension(settings));
}

function settingsExtension(settings: EditorSettings): Extension {
    return [
        cachedTheme(settings.appearance, settings.fontSize),
        settings.lineWrap ? EditorView.lineWrapping : [],
        // Goes through CodeMirror, which owns contentDOM's attributes and
        // resets the ones it doesn't know about whenever it rewrites them.
        EditorView.contentAttributes.of({ spellcheck: String(settings.spellCheck) }),
    ];
}

const themes = new Map<string, Extension>();

/// Each built theme mounts its own stylesheet for the life of the page, so
/// building one per note load would pile them up.
function cachedTheme(appearance: EditorAppearance, fontSize: number): Extension {
    const key = `${appearance}/${fontSize}`;
    let theme = themes.get(key);
    if (!theme) {
        theme = buildTheme(appearance, fontSize);
        themes.set(key, theme);
    }
    return theme;
}
