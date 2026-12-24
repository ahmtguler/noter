import AppKit
import SwiftUI

/// Owns the popup panel, persists its frame, and coordinates show/hide/toggle.
@MainActor
final class PanelController: NSObject {
    typealias ContentFactory = () -> AnyView

    private var panel: PopupPanel?
    private var keyMonitor: PanelKeyMonitor?
    private var defaultsObserver: NSObjectProtocol?
    private let defaults: UserDefaults
    private let contentFactory: ContentFactory
    private(set) var lastHiddenAt: Date?
    /// Suppresses hide-on-blur briefly after a programmatic show so transient
    /// activation glitches (LSUIElement apps don't reliably hold key focus
    /// across modal-window close transitions) don't dismiss the panel.
    private var suppressHideUntil: Date?
    private let suppressHideWindow: TimeInterval = 0.6
    /// Shared field editor for the switcher's search field. `isFieldEditor`
    /// is load-bearing: without it, Return/Tab/first-responder semantics of a
    /// field editor don't apply and NSTextField editing breaks subtly.
    private lazy var searchFieldEditor: ArrowCursorFieldEditor = {
        let editor = ArrowCursorFieldEditor()
        editor.isFieldEditor = true
        return editor
    }()

    var onWillShow: (() -> Void)?
    /// Fires when the popup regains key focus after losing it, but not for the
    /// focus that `show()` itself causes. `onWillShow` already covers that, and
    /// a pinned popup otherwise never shows again to trigger it.
    var onDidBecomeKey: (() -> Void)?
    private var lostKeySinceShow = false

    init(
        defaults: UserDefaults = .standard,
        contentFactory: @escaping ContentFactory = { AnyView(EmptyView()) }
    ) {
        self.defaults = defaults
        self.contentFactory = contentFactory
        super.init()
        // React to theme changes immediately so the visual effect view's
        // appearance follows the user's choice, even while the panel is open.
        defaultsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification,
            object: defaults,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.applyAppearance()
            }
        }
        // The X button and ⌘W. Selector-based so it runs synchronously and
        // needs no token to remove.
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(hideRequested),
            name: .noterHidePanel,
            object: nil
        )
    }

    @objc
    private func hideRequested() {
        hide()
    }

    /// `isolated` so the deinit runs on the main actor, where the observer
    /// token lives. A plain deinit is nonisolated and Swift 6 refuses to let it
    /// touch this class's non-Sendable state at all.
    isolated deinit {
        if let defaultsObserver {
            NotificationCenter.default.removeObserver(defaultsObserver)
        }
    }

    func toggle() {
        if let panel, panel.isVisible {
            hide()
        } else {
            show()
        }
    }

    func show() {
        onWillShow?()
        let panel = ensurePanel()
        applyAppearance()
        restoreFrame(into: panel)
        suppressHideUntil = Date().addingTimeInterval(suppressHideWindow)
        lostKeySinceShow = false
        NSApp.activate(ignoringOtherApps: true)
        panel.orderFrontRegardless()
        panel.makeKey()
        keyMonitor?.install()
        // Focus the editor so the caret is ready the instant the popup appears
        // — no click needed. Deferred a tick so it lands after the window has
        // finished becoming key. RootView ignores this while an overlay is up.
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .noterFocusEditor, object: nil)
        }
    }

    private func applyAppearance() {
        let raw = defaults.string(forKey: SettingsKey.editorTheme) ?? SettingsKey.defaultEditorTheme
        let preference = EditorAppearancePreference(rawValue: raw) ?? .system
        // Drive the choice through `NSApp.appearance` so explicit dark and
        // system-dark resolve through the *same* path (panel inherits, no
        // per-window appearance override). Setting `panel.appearance` directly
        // produces a subtly different chrome (HUD-style lighter edge) than
        // letting the window inherit from the app — which is the bug we're
        // working around here.
        NSApp.appearance = preference.nsAppearance
        panel?.appearance = nil
    }

    func hide() {
        lastHiddenAt = Date()
        keyMonitor?.uninstall()
        panel?.orderOut(nil)
    }

    var isVisible: Bool {
        panel?.isVisible ?? false
    }

    private func ensurePanel() -> PopupPanel {
        if let panel {
            return panel
        }
        let panel = PopupPanel()
        panel.delegate = self
        let host = NSHostingView(rootView: contentFactory())
        host.frame = panel.contentView?.bounds ?? .zero
        host.autoresizingMask = [.width, .height]
        panel.contentView = host
        self.panel = panel
        keyMonitor = PanelKeyMonitor(panel: panel)
        return panel
    }

    private func restoreFrame(into panel: PopupPanel) {
        if let saved = defaults.string(forKey: SettingsKey.popupFrame) {
            let frame = NSRectFromString(saved)
            if frame != .zero, isOnVisibleScreen(frame) {
                panel.setFrame(frame, display: false)
                return
            }
        }
        panel.center()
    }

    /// Guard against frames saved on a screen that's no longer attached, or so
    /// far off-screen that the panel would appear invisible.
    private func isOnVisibleScreen(_ frame: NSRect) -> Bool {
        guard frame.width > 100, frame.height > 100 else { return false }
        return NSScreen.screens.contains { $0.visibleFrame.intersects(frame) }
    }

    fileprivate func persistFrame() {
        guard let frame = panel?.frame else { return }
        defaults.set(NSStringFromRect(frame), forKey: SettingsKey.popupFrame)
    }
}

extension PanelController: NSWindowDelegate {
    /// The switcher's search field gets a field editor that never asserts the
    /// I-beam (see `ArrowCursorFieldEditor` for the why). Every other text
    /// client in this window — there are none today — keeps the default
    /// editor by returning nil.
    func windowWillReturnFieldEditor(_: NSWindow, to client: Any?) -> Any? {
        guard client is SearchField.SwitcherSearchTextField else { return nil }
        return searchFieldEditor
    }

    func windowDidMove(_: Notification) {
        persistFrame()
    }

    func windowDidResize(_: Notification) {
        persistFrame()
    }

    func windowWillClose(_: Notification) {
        persistFrame()
    }

    func windowDidBecomeKey(_: Notification) {
        guard lostKeySinceShow else { return }
        lostKeySinceShow = false
        // Focus can bounce once while the app activates; the show that caused
        // it read the vault a moment ago.
        guard !isJustShown else { return }
        onDidBecomeKey?()
    }

    func windowDidResignKey(_: Notification) {
        lostKeySinceShow = true
        guard !defaults.bool(forKey: SettingsKey.pinned) else { return }
        if isJustShown {
            return
        }
        // Don't hide if focus moved to another window of *this* app (most
        // commonly the Preferences window). The user is still working with
        // Noter — it would be jarring for the popup to disappear behind a
        // dialog they just opened. The popup is restored to its normal
        // hide-on-blur behaviour as soon as the other window closes and
        // some external app gains focus.
        if hasOtherVisibleAppWindow {
            return
        }
        hide()
    }

    private var isJustShown: Bool {
        guard let suppressHideUntil else { return false }
        return Date() < suppressHideUntil
    }

    private var hasOtherVisibleAppWindow: Bool {
        NSApp.windows.contains { window in
            window !== panel && window.isVisible && window.canBecomeKey
        }
    }
}
