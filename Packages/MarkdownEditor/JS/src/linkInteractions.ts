// Click + hover behaviour for rendered Markdown links.
//
// - Plain click → opens the URL via the Swift host (`openURL`).
// - Hover for 300ms → posts `linkInspect` so the host can show a popover
//   with Copy / Edit. The hover position is reported in WKWebView-relative
//   coordinates (`getBoundingClientRect`); the host translates if needed.
//   Only for `[text](url)`: the popover's edits are written in that form, and a
//   bare address already shows everything the popover would.
//
// The live preview marks what can be opened with `cm-link-target`. Going by
// that element rather than by the nearest document position keeps the empty
// space after a link at the end of a line from acting as part of it.

import { EditorView, ViewPlugin, ViewUpdate } from "@codemirror/view";

import { LinkTarget, linkTargetAt } from "./links";

interface BridgePost {
    (msg: object): void;
}

const HOVER_DELAY_MS = 300;

export function makeLinkInteractions(post: BridgePost) {
    return ViewPlugin.fromClass(
        class {
            hoverTimer: number | null = null;
            hoveredFrom: number | null = null;

            update(update: ViewUpdate) {
                // The link under a pending hover may have moved or gone.
                if (update.docChanged) this.clearHover();
            }

            destroy() {
                this.clearHover();
            }

            clearHover() {
                if (this.hoverTimer != null) window.clearTimeout(this.hoverTimer);
                this.hoverTimer = null;
                this.hoveredFrom = null;
            }
        },
        {
            eventHandlers: {
                click(event, view) {
                    const link = linkUnder(event, view);
                    if (!link) return false;
                    // Releasing the mouse after selecting link text is also a
                    // click, but not one meant to open anything.
                    if (!view.state.selection.main.empty) return false;
                    event.preventDefault();
                    event.stopPropagation();
                    post({ kind: "openURL", url: link.url });
                    return true;
                },
                mousemove(event, view) {
                    const link = linkUnder(event, view);
                    if (!link?.editable) {
                        this.clearHover();
                        return false;
                    }
                    // Same link as last poll — let the existing timer ride.
                    if (link.from === this.hoveredFrom) return false;
                    this.clearHover();
                    this.hoveredFrom = link.from;
                    this.hoverTimer = window.setTimeout(() => {
                        this.hoverTimer = null;
                        const rect = linkRect(view, link);
                        if (!rect) return;
                        const { url, from, to } = link;
                        post({ kind: "linkInspect", url, from, to, rect });
                    }, HOVER_DELAY_MS);
                    return false;
                },
                mouseleave() {
                    this.clearHover();
                    return false;
                },
            },
        }
    );
}

function linkUnder(event: MouseEvent, view: EditorView): LinkTarget | null {
    if (!(event.target instanceof Element)) return null;
    const element = event.target.closest(".cm-link-target");
    if (!element) return null;
    return linkTargetAt(view.state, view.posAtDOM(element));
}

/// Returns the on-screen bounds of the visible link text (which is what the
/// user actually sees, since the URL portion is hidden by livePreview). Uses
/// `coordsAtPos` from CodeMirror so we get the line-rendered geometry rather
/// than any source-text DOM node.
function linkRect(
    view: EditorView,
    link: LinkTarget
): { x: number; y: number; width: number; height: number } | null {
    const start = view.coordsAtPos(link.visible.from, 1);
    const end = view.coordsAtPos(link.visible.to, -1);
    if (!start || !end) return null;
    const x = Math.min(start.left, end.left);
    const right = Math.max(start.right, end.right);
    const y = Math.min(start.top, end.top);
    const bottom = Math.max(start.bottom, end.bottom);
    return { x, y: y, width: right - x, height: bottom - y };
}
