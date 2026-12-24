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
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        text = Self.stored(in: defaults)
    }

    /// Stores the name if it's usable, otherwise puts the current one back.
    /// Returns whether the setting changed, meaning the vault needs a reload.
    func commit() -> Bool {
        let current = Self.stored(in: defaults)
        let name = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name != current else {
            text = current
            return false
        }
        defaults.set(name, forKey: SettingsKey.subfolder)
        text = name
        return true
    }

    /// Picks up a value stored elsewhere, dropping anything uncommitted.
    func reset() {
        text = Self.stored(in: defaults)
    }

    private static func stored(in defaults: UserDefaults) -> String {
        let raw = defaults.string(forKey: SettingsKey.subfolder) ?? ""
        let isBlank = raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return isBlank ? SettingsKey.defaultSubfolder : raw
    }
}
