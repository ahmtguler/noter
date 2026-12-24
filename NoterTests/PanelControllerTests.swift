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

    private func isolatedDefaults() throws -> UserDefaults {
        try #require(UserDefaults(suiteName: UUID().uuidString))
    }
}
