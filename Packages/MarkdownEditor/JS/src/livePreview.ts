// Live-preview ViewPlugin that hides markdown markers and replaces structural
// pieces (bullets, task checkboxes) with custom widgets. What gets decorated is
// decided in decorations.ts; this file ties it to the view.

import { DecorationSet, EditorView, ViewPlugin, ViewUpdate } from "@codemirror/view";
import { syntaxTree } from "@codemirror/language";

import { computeDecorations } from "./decorations";

export const livePreviewPlugin = ViewPlugin.fromClass(
    class {
        decorations: DecorationSet;

        constructor(view: EditorView) {
            this.decorations = computeDecorations(view.state, view.visibleRanges);
        }

        update(update: ViewUpdate): void {
            // Long notes are parsed in the background after they appear. The
            // tree is replaced when that gets further, with no change to the
            // document or viewport.
            const parsed = syntaxTree(update.startState) !== syntaxTree(update.state);
            if (update.docChanged || update.viewportChanged || parsed) {
                this.decorations = computeDecorations(update.state, update.view.visibleRanges);
            }
        }
    },
    {
        decorations: (plugin) => plugin.decorations,
    }
);

/// Click handler for the task checkbox widget. We use mousedown to intercept
/// before the editor processes the click for cursor placement.
export const taskCheckboxClickHandler = EditorView.domEventHandlers({
    mousedown(event, view) {
        const target = event.target as HTMLElement | null;
        if (!target?.classList.contains("cm-task-checkbox")) return false;
        const pos = view.posAtDOM(target);
        if (pos < 0) return false;
        const line = view.state.doc.lineAt(pos);
        const match = line.text.match(/^(\s*[-*+]\s+\[)([xX ])(\])/);
        if (!match) return false;
        const charPos = line.from + match[1].length;
        const next = match[2] === " " ? "x" : " ";
        view.dispatch({
            changes: { from: charPos, to: charPos + 1, insert: next },
        });
        event.preventDefault();
        event.stopPropagation();
        return true;
    },
});
