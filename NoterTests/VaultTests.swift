import Foundation
@testable import Noter
import Testing

@MainActor
struct VaultTests {
    @Test(arguments: [
        ("Quick Notes", "Quick Notes"),
        ("a/b", "a/b"),
        ("a//b/", "a/b"),
        ("../x", "x"),
        ("/abs", "abs"),
        ("a/../../x", "a/x"),
        ("./a/ .. /b", "a/b"),
        ("..notes/v1..2", "..notes/v1..2"),
        // Trimming would point existing users at a different, empty folder.
        ("Notes ", "Notes "),
        ("..", SettingsKey.defaultSubfolder),
        ("/", SettingsKey.defaultSubfolder),
        ("   ", SettingsKey.defaultSubfolder),
        ("", SettingsKey.defaultSubfolder)
    ])
    func subfolderStaysInsideTheVault(raw: String, expected: String) {
        #expect(Vault.sanitizedSubfolder(raw) == expected)
    }
}
