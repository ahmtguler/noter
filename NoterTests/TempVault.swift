import Foundation
import Testing

/// Runs `work` against a throwaway vault and preferences domain.
///
/// The defaults must be isolated: the tests are hosted by the real app, so
/// `.standard` is the user's own preferences and a pin written there would
/// outlive the test. The notes folder is nested one level down because
/// `NoteStore` also looks at its *siblings* (the legacy trash migration), and
/// parallel tests must not share those.
@MainActor
func withTempVault(_ work: (URL, UserDefaults) throws -> Void) throws {
    let id = UUID().uuidString
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("NoterTests-\(id)")
    let folder = root.appendingPathComponent("Notes")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let defaults = try #require(UserDefaults(suiteName: id))
    defer {
        try? FileManager.default.removeItem(at: root)
        defaults.removePersistentDomain(forName: id)
    }
    try work(folder, defaults)
}

func read(_ url: URL) throws -> String {
    try String(contentsOf: url, encoding: .utf8)
}

func write(_ body: String, to url: URL) throws {
    try body.write(to: url, atomically: true, encoding: .utf8)
}

func setModified(_ date: Date, of url: URL) throws {
    try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
}

/// Every visible entry's name exactly as the file system stores it. Existence
/// checks can't see a case-only rename on a case-insensitive volume.
func fileNames(in folder: URL) throws -> [String] {
    try FileManager.default.contentsOfDirectory(atPath: folder.path)
        .filter { !$0.hasPrefix(".") && $0 != "Recently Deleted" }
        .sorted()
}

/// Runs `work` while nothing in `folder` can be created or replaced, which is
/// how a vault on a locked or read-only volume behaves.
@MainActor
func withoutWriteAccess(to folder: URL, _ work: () throws -> Void) throws {
    try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.path)
    defer {
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
    }
    try work()
}
