import Foundation

/// Resolves the on-disk folder for notes. Prefers the user-chosen vault (via
/// security-scoped bookmark) and falls back to the sandboxed app's Application
/// Support directory if no vault is configured yet.
@MainActor
enum Vault {
    static func notesFolder(defaults: UserDefaults = .standard) throws -> URL {
        let subfolder = sanitizedSubfolder(defaults.string(forKey: SettingsKey.subfolder) ?? "")
        if let vault = VaultBookmark.resolve(from: defaults) {
            let folder = vault.appendingPathComponent(subfolder, isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            return folder
        }
        let support = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let folder = support
            .appendingPathComponent("Noter", isDirectory: true)
            .appendingPathComponent(subfolder, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// The subfolder preference as a path that can only lead further into the
    /// vault. It is free text, and "../x" would have put the notes, and the
    /// trash purge, in a folder the user never picked for Noter. Real names are
    /// kept as typed, so an existing folder is still found.
    static func sanitizedSubfolder(_ raw: String) -> String {
        let components = raw.components(separatedBy: "/").filter { component in
            !["", ".", ".."].contains(component.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return components.isEmpty ? SettingsKey.defaultSubfolder : components.joined(separator: "/")
    }
}
