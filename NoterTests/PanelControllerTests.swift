import AppKit
@testable import Noter
import Testing

/// None of these call `show()`: that would put a real window on the screen of
/// whoever is running the tests.
@MainActor
struct PanelControllerTests {
    @Test
    func closingFromTheTitleBarStampsWhenThePopupWasHidden() throws {
        let controller = try PanelController(defaults: isolatedDefaults())
        #expect(controller.lastHiddenAt == nil)
        NotificationCenter.default.post(name: .noterHidePanel, object: nil)
        #expect(controller.lastHiddenAt != nil)
    }

    @Test
    func regainingFocusFiresOnlyAfterFocusWasLost() throws {
        let defaults = try isolatedDefaults()
        // Pinned, so losing focus leaves the popup up.
        defaults.set(true, forKey: SettingsKey.pinned)
        let controller = PanelController(defaults: defaults)
        var refreshes = 0
        controller.onDidBecomeKey = { refreshes += 1 }
        let notification = Notification(name: NSWindow.didBecomeKeyNotification)

        // The focus that comes with being shown.
        controller.windowDidBecomeKey(notification)
        #expect(refreshes == 0)

        controller.windowDidResignKey(notification)
        controller.windowDidBecomeKey(notification)
        #expect(refreshes == 1)

        controller.windowDidBecomeKey(notification)
        #expect(refreshes == 1)
    }

    private func isolatedDefaults() throws -> UserDefaults {
        try #require(UserDefaults(suiteName: UUID().uuidString))
    }
}
