// Keyboard shortcuts for the formatting commands, matching the toolbar tooltips.

import { EditorView, KeyBinding, keymap } from "@codemirror/view";
import { Prec } from "@codemirror/state";
import { applyCommand, PostFn, toggleTaskCheckbox } from "./commands";

interface Shortcut {
    key: string;
    command: string;
    arg?: string;
}

const letterShortcuts: Shortcut[] = [
    { key: "Mod-b", command: "bold" },
    { key: "Mod-i", command: "italic" },
    { key: "Mod-u", command: "underline" },
    { key: "Shift-Mod-x", command: "strikethrough" },
    { key: "Mod-e", command: "code" },
    // ⌘K belongs to the command palette, which takes it before the web view.
    { key: "Shift-Mod-k", command: "link" },
    { key: "Shift-Mod-t", command: "todo" },
];

// Digits go by physical key (`event.code`) instead of a CodeMirror key name.
// With ⇧ or ⌥ held the event names the produced character, and CodeMirror's
// fallback to `keyCode` doesn't recover the digit either: WebKit derives that
// from the character too, so ⇧⌘7 arrives as the "/" key on German and Turkish
// layouts, and ⌥⌘3 as the quote key on a French one.
const digitShortcuts: Shortcut[] = [
    { key: "Alt-Digit1", command: "heading", arg: "1" },
    { key: "Alt-Digit2", command: "heading", arg: "2" },
    { key: "Alt-Digit3", command: "heading", arg: "3" },
    { key: "Shift-Digit7", command: "numberedList" },
    { key: "Shift-Digit8", command: "bulletList" },
];

function digitShortcutFor(event: KeyboardEvent): Shortcut | undefined {
    if (!event.metaKey || event.ctrlKey || event.altKey === event.shiftKey) return undefined;
    const pressed = `${event.altKey ? "Alt" : "Shift"}-${event.code}`;
    return digitShortcuts.find(({ key }) => key === pressed);
}

export function formattingKeymap(post: PostFn) {
    // Always reports the key as handled, even when the command had nothing to
    // do. Falling through would reach the default keymap, where ⇧⌘K deletes
    // the line.
    const run = (view: EditorView, { command, arg }: Shortcut): boolean => {
        applyCommand(view, command, arg ?? null, post);
        return true;
    };
    const bindings: KeyBinding[] = [
        ...letterShortcuts.map((shortcut) => ({
            key: shortcut.key,
            run: (view: EditorView) => run(view, shortcut),
        })),
        {
            any(view, event) {
                const shortcut = digitShortcutFor(event);
                return shortcut ? run(view, shortcut) : false;
            },
        },
        { key: "Mod-Enter", run: toggleTaskCheckbox },
    ];
    // Above the default keymap, which claims ⌘I, ⌘U, ⇧⌘K and ⌘Enter itself.
    return Prec.high(keymap.of(bindings));
}
