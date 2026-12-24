import AppKit
import Foundation

/// Local key event monitor that intercepts `⌘N` / `⌘P` / `⌘K` / `⌘W` /
/// `⌘,` and `⇧⌘⌫` before the hosted WKWebView consumes them. Posts notifications
/// that `RootView`, `PanelController` and `AppDelegate` listen for. Active only
/// while the popup window is key.
@MainActor
final class PanelKeyMonitor {
    private weak var panel: NSWindow?
    private var monitor: Any?

    init(panel: NSWindow) {
        self.panel = panel
    }

    /// `isolated` so the deinit runs on the main actor, where the monitor token
    /// lives — and where `NSEvent.removeMonitor` must be called anyway.
    isolated deinit {
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
    }

    func install() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            return handle(event)
        }
    }

    func uninstall() {
        guard let monitor else { return }
        NSEvent.removeMonitor(monitor)
        self.monitor = nil
    }

    func handle(_ event: NSEvent) -> NSEvent? {
        guard let panel, panel.isKeyWindow else { return event }
        // Not the whole device-independent mask: that includes Caps Lock, which
        // would make every chord below stop matching.
        let modifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
        // ⇧⌘⌫ — delete the active note (the open note, or the switcher's
        // highlighted row). keyCode 51 is delete/backspace; matching the code
        // avoids the awkward DEL character `charactersIgnoringModifiers` yields.
        if modifiers == [.command, .shift], event.keyCode == 51 {
            // Each delete opens the next note, so a held key would otherwise
            // work its way through the whole vault.
            guard !event.isARepeat else { return nil }
            NotificationCenter.default.post(name: .noterDeleteActiveNote, object: nil)
            return nil
        }
        guard modifiers == .command else { return event }
        switch event.charactersIgnoringModifiers?.lowercased() {
        case "n":
            NotificationCenter.default.post(name: .noterNewNote, object: nil)
            return nil
        case "p":
            NotificationCenter.default.post(name: .noterShowSwitcher, object: nil)
            return nil
        case "k":
            NotificationCenter.default.post(name: .noterShowCommandPalette, object: nil)
            return nil
        case "w":
            NotificationCenter.default.post(name: .noterHidePanel, object: nil)
            return nil
        case ",":
            NotificationCenter.default.post(name: .noterShowPreferences, object: nil)
            return nil
        default:
            return event
        }
    }
}

extension Notification.Name {
    static let noterNewNote = Notification.Name("codes.ahmet.noter.newNote")
    static let noterShowSwitcher = Notification.Name("codes.ahmet.noter.showSwitcher")
    static let noterShowCommandPalette = Notification.Name("codes.ahmet.noter.showCommandPalette")
    static let noterHidePanel = Notification.Name("codes.ahmet.noter.hidePanel")
    static let noterShowPreferences = Notification.Name("codes.ahmet.noter.showPreferences")
    static let noterDeleteActiveNote = Notification.Name("codes.ahmet.noter.deleteActiveNote")
    static let noterFocusEditor = Notification.Name("codes.ahmet.noter.focusEditor")
}
