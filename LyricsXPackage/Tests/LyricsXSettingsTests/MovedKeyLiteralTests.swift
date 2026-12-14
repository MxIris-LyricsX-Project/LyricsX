import Foundation
import Testing
@testable import LyricsXSettings

// The moved preferences are gone from Global.swift, so `defaults[.key]` no
// longer compiles; but `defaults.bool(forKey: "DesktopLyricsEnabled")` would,
// and would read a value frozen at the update. No Swift file in the app names
// a moved key as a string, except the few that still have to, listed here.

/// `LyricsX/`, from this file's place in the repository.
private let applicationRepositoryURL = URL(filePath: #filePath)
    .deletingLastPathComponent() // MovedKeyLiteralTests.swift
    .deletingLastPathComponent() // LyricsXSettingsTests
    .deletingLastPathComponent() // Tests
    .deletingLastPathComponent() // LyricsXPackage

/// Moved key names a file may still spell, and why.
private let permittedLiterals: [String: Set<String>] = [
    // The two values the app still writes into sharedDefaults, the suite
    // LyricsXHelper reads under these names.
    "LyricsX/Utility/Global.swift": ["LaunchAndQuitWithPlayer", "PreferredPlayerIndex"],
    // Runs before the settings migration and writes the old domain, which the
    // migration then copies from.
    "LyricsX/Component/UserDefaultsMigrator.swift": ["LyricsSourceOrderingMode"],
]

@Test
func noMovedKeyIsReadThroughUserDefaults() throws {
    let movedKeyNames = LegacySettingsKey.all.map(\.name)
    let sourceDirectoryURL = applicationRepositoryURL.appending(path: "LyricsX", directoryHint: .isDirectory)
    let enumerator = try #require(FileManager.default.enumerator(at: sourceDirectoryURL, includingPropertiesForKeys: nil))

    var findings: [String] = []
    var scannedFileCount = 0
    for case let fileURL as URL in enumerator where fileURL.pathExtension == "swift" {
        scannedFileCount += 1
        let relativePath = String(fileURL.path.dropFirst(applicationRepositoryURL.path.count + 1))
        let source = try String(contentsOf: fileURL, encoding: .utf8)
        let permitted = permittedLiterals[relativePath] ?? []
        for name in movedKeyNames where !permitted.contains(name) && source.contains("\"\(name)\"") {
            findings.append("\(relativePath): \"\(name)\"")
        }
    }

    #expect(scannedFileCount > 50)
    #expect(findings.isEmpty, "moved keys spelled as strings: \(findings)")
}
