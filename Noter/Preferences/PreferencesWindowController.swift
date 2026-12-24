import AppKit
import SwiftUI

/// Standalone window for the Preferences UI. SwiftUI's `Settings` scene
/// doesn't reliably surface in `LSUIElement` apps because the standard
/// "Preferences…" menu item lives on the main menu, which background
/// apps don't have. Hosting Preferences in our own NSWindow gives us a
/// dependable open path from both ⌘, and the menu-bar item.
@MainActor
final class PreferencesWindowController: NSObject {
    private let app: AppViewModel
    private let subfolder = SubfolderDraft()
    private var window: NSWindow?

    init(app: AppViewModel) {
        self.app = app
        super.init()
    }

    func show() {
        let window = ensureWindow()
        // Ensure the app is active so the prefs window can become key.
        // Without this, a popup-only LSUIElement app may fail to bring
        // the window forward.
        NSApp.activate(ignoringOtherApps: true)
        if !window.isVisible {
            subfolder.reset()
            window.center()
        }
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
    }

    private func ensureWindow() -> NSWindow {
        if let window {
            return window
        }
        let hostingController = NSHostingController(rootView: PreferencesView(app: app, subfolder: subfolder))
        let window = PreferencesWindow(contentViewController: hostingController)
        window.title = "Noter Preferences"
        window.styleMask = [.titled, .closable, .fullSizeContentView]
        window.isReleasedWhenClosed = false
        window.titlebarAppearsTransparent = false
        window.standardWindowButton(.miniaturizeButton)?.isHidden = true
        window.standardWindowButton(.zoomButton)?.isHidden = true
        window.collectionBehavior = [.fullScreenAuxiliary, .moveToActiveSpace]
        window.setContentSize(NSSize(width: 520, height: 520))
        window.delegate = self
        self.window = window
        return window
    }
}

/// ⌘W normally comes from the File menu, which an `LSUIElement` app lacks.
private final class PreferencesWindow: NSWindow {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
        if modifiers == .command, event.charactersIgnoringModifiers?.lowercased() == "w" {
            performClose(nil)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

extension PreferencesWindowController: NSWindowDelegate {
    /// Closing doesn't reliably end editing in the hosted view, so a subfolder
    /// typed without pressing Enter is committed here.
    ///
    /// When prefs closes we also hand key focus back to the visible popup so its
    /// own `windowDidResignKey` fires the next time the user clicks away,
    /// restoring normal hide-on-blur behaviour. Without this, the popup
    /// would have been frozen as "non-key but visible" since Preferences took
    /// key from it on open.
    func windowWillClose(_: Notification) {
        subfolder.apply(to: app)
        guard let popup = NSApp.windows.first(where: { window in
            window !== self.window && window.isVisible && window.canBecomeKey
        }) else { return }
        popup.makeKey()
    }
}
