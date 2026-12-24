import Foundation
@testable import Noter
import Testing

@MainActor
struct SubfolderDraftTests {
    private let defaults: UserDefaults

    init() throws {
        defaults = try #require(UserDefaults(suiteName: UUID().uuidString))
        defaults.set("Inbox", forKey: SettingsKey.subfolder)
    }

    @Test
    func typingDoesNotTouchTheStoredName() {
        let draft = SubfolderDraft(defaults: defaults)
        draft.text = "Inb"
        #expect(defaults.string(forKey: SettingsKey.subfolder) == "Inbox")
    }

    @Test
    func commitStoresTheTrimmedNameOnce() {
        let draft = SubfolderDraft(defaults: defaults)
        draft.text = "  Notes "
        #expect(draft.commit())
        #expect(draft.text == "Notes")
        #expect(defaults.string(forKey: SettingsKey.subfolder) == "Notes")
        // Enter followed by closing the window must not reload twice.
        #expect(!draft.commit())
    }

    @Test
    func blankNameIsIgnoredAndRestored() {
        let draft = SubfolderDraft(defaults: defaults)
        draft.text = "   "
        #expect(!draft.commit())
        #expect(draft.text == "Inbox")
        #expect(defaults.string(forKey: SettingsKey.subfolder) == "Inbox")
    }

    @Test
    func fallsBackToTheDefaultWhenNothingIsStored() {
        defaults.removeObject(forKey: SettingsKey.subfolder)
        let draft = SubfolderDraft(defaults: defaults)
        #expect(draft.text == SettingsKey.defaultSubfolder)
        #expect(!draft.commit())
    }
}
