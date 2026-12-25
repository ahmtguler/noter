import Combine
import Foundation

/// The subfolder name while it's being typed, kept apart from the stored
/// setting until the user is done with it.
///
/// The field used to be bound straight to defaults, so every keystroke was
/// saved but the vault only reloaded on Enter. Typing half a name and closing
/// the window left that half in place to take effect at the next launch.
@MainActor
final class SubfolderDraft: ObservableObject {
    @Published var text: String
    /// Why the last name wasn't accepted; nil if it was.
    @Published private(set) var rejection: String?

    /// What the field was last filled with. Only a difference from this is the
    /// user's doing: the stored value may have changed since, or hold spaces
    /// that trimming would turn into another folder.
    private var loaded: String
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        loaded = Self.stored(in: defaults)
        text = loaded
    }

    /// Stores an edited name and moves the app to that folder. If the folder
    /// can't be used the old name goes back, because Noter couldn't start with
    /// a stored name it can't open.
    ///
    /// `vaultChanged` reloads even if the name is the same.
    func apply(to app: AppViewModel, vaultChanged: Bool = false) {
        let previous = defaults.string(forKey: SettingsKey.subfolder)
        let name = text
        let isNew = commit()
        guard isNew || vaultChanged else { return }
        rejection = nil
        guard !app.reloadVault(), isNew else { return }
        defaults.set(previous, forKey: SettingsKey.subfolder)
        reset()
        rejection = "“\(name)” can’t be used as a folder."
        if vaultChanged {
            app.reloadVault()
        }
    }

    /// Stores the name if it was edited into a usable one, otherwise shows the
    /// current one again. Returns whether the setting changed.
    func commit() -> Bool {
        let current = Self.stored(in: defaults)
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // Stored the way `Vault` will read it, so "../x" doesn't stay on show
        // while the notes are really in "x".
        let name = Vault.sanitizedSubfolder(trimmed)
        guard text != loaded, !trimmed.isEmpty, name != current else {
            show(current)
            return false
        }
        defaults.set(name, forKey: SettingsKey.subfolder)
        show(name)
        return true
    }

    /// Picks up a value stored elsewhere, dropping anything uncommitted.
    func reset() {
        show(Self.stored(in: defaults))
        rejection = nil
    }

    private func show(_ name: String) {
        loaded = name
        text = name
    }

    private static func stored(in defaults: UserDefaults) -> String {
        let raw = defaults.string(forKey: SettingsKey.subfolder) ?? ""
        let isBlank = raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return isBlank ? SettingsKey.defaultSubfolder : raw
    }
}
