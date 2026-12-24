import AppKit
@testable import Noter
import Testing

@MainActor
struct TestHostTests {
    /// The test host is the real app under the real bundle id. If it finishes
    /// launching normally, every test run touches the user's vault and login
    /// item, so the delegate must stay inert here.
    @Test
    func hostAppDoesNotOpenTheUsersVault() {
        let delegate = AppDelegate()
        delegate.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        #expect(delegate.app == nil)
    }
}
