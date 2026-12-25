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
    func commitShowsTheFolderThatIsReallyUsed() {
        let draft = SubfolderDraft(defaults: defaults)
        draft.text = "../../Notes//Daily/"
        #expect(draft.commit())
        #expect(draft.text == "Notes/Daily")
        #expect(defaults.string(forKey: SettingsKey.subfolder) == "Notes/Daily")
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
    func anUntouchedNameIsNeverStored() {
        defaults.set("Notes ", forKey: SettingsKey.subfolder)
        let draft = SubfolderDraft(defaults: defaults)
        #expect(!draft.commit())
        #expect(defaults.string(forKey: SettingsKey.subfolder) == "Notes ")

        // Set from the onboarding window while this one was open.
        defaults.set("Elsewhere", forKey: SettingsKey.subfolder)
        #expect(!draft.commit())
        #expect(draft.text == "Elsewhere")
        #expect(defaults.string(forKey: SettingsKey.subfolder) == "Elsewhere")
    }

    @Test
    func aNameThatCannotBeAFolderIsRolledBack() throws {
        try withTempVault { root, defaults in
            defaults.set("Inbox", forKey: SettingsKey.subfolder)
            try write("x", to: root.appendingPathComponent("Ideas.md"))
            let app = try AppViewModel(defaults: defaults) { defaults in
                root.appendingPathComponent(defaults.string(forKey: SettingsKey.subfolder) ?? "")
            }
            let draft = SubfolderDraft(defaults: defaults)

            draft.text = "Ideas.md"
            draft.apply(to: app)

            #expect(defaults.string(forKey: SettingsKey.subfolder) == "Inbox")
            #expect(draft.text == "Inbox")
            #expect(draft.rejection != nil)
            #expect(app.store.folder.lastPathComponent == "Inbox")

            draft.text = "Ideas"
            draft.apply(to: app)
            #expect(draft.rejection == nil)
            #expect(app.store.folder.lastPathComponent == "Ideas")
        }
    }

    @Test
    func fallsBackToTheDefaultWhenNothingIsStored() {
        defaults.removeObject(forKey: SettingsKey.subfolder)
        let draft = SubfolderDraft(defaults: defaults)
        #expect(draft.text == SettingsKey.defaultSubfolder)
        #expect(!draft.commit())
    }
}
