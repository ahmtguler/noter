import AppKit
@testable import Noter
import Testing

@MainActor
struct PanelKeyMonitorTests {
    private final class KeyWindow: NSWindow {
        override var isKeyWindow: Bool {
            true
        }
    }

    private let window = KeyWindow()

    @Test
    func commandWAsksThePopupToHide() throws {
        #expect(try posts(.noterHidePanel, for: event("w", keyCode: 13, modifiers: .command)) == 1)
    }

    @Test
    func chordsWorkWithCapsLockOn() throws {
        #expect(try posts(.noterHidePanel, for: event("W", keyCode: 13, modifiers: [.command, .capsLock])) == 1)
    }

    @Test
    func holdingDeleteRemovesOnlyOneNote() throws {
        let chord: NSEvent.ModifierFlags = [.command, .shift]
        #expect(try posts(.noterDeleteActiveNote, for: event("\u{7F}", keyCode: 51, modifiers: chord)) == 1)
        let held = try event("\u{7F}", keyCode: 51, modifiers: chord, isRepeat: true)
        #expect(posts(.noterDeleteActiveNote, for: held) == 0)
    }

    /// How many times handling `event` posts `name`. The monitor must also
    /// swallow the event so the web view never sees it.
    private func posts(_ name: Notification.Name, for event: NSEvent) -> Int {
        final class Counter: NSObject {
            var count = 0
            @objc func increment() {
                count += 1
            }
        }
        let counter = Counter()
        NotificationCenter.default.addObserver(counter, selector: #selector(Counter.increment), name: name, object: nil)
        #expect(PanelKeyMonitor(panel: window).handle(event) == nil)
        return counter.count
    }

    private func event(
        _ characters: String,
        keyCode: UInt16,
        modifiers: NSEvent.ModifierFlags,
        isRepeat: Bool = false
    ) throws -> NSEvent {
        try #require(NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: modifiers,
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            characters: characters,
            charactersIgnoringModifiers: characters,
            isARepeat: isRepeat,
            keyCode: keyCode
        ))
    }
}
