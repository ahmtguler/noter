import AppKit

/// The "Choose…" flow behind the vault folder, shared by Preferences and
/// onboarding.
@MainActor
enum VaultPicker {
    /// Asks for a folder and bookmarks it. Returns false if the user cancelled
    /// or the bookmark couldn't be saved.
    static func chooseAndSave() -> Bool {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.message = "Choose your Obsidian vault folder"
        panel.prompt = "Select Vault"
        guard panel.runModal() == .OK, let url = panel.url else { return false }
        do {
            try VaultBookmark.save(url)
            return true
        } catch {
            NSLog("[Noter] could not save vault bookmark: \(error)")
            return false
        }
    }
}
