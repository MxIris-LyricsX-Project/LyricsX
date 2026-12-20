import Foundation
import Testing
@testable import LyricsSettings

// The moved preferences are gone from Global.swift, so `defaults[.key]` no
// longer compiles; but `defaults.bool(forKey: "DesktopLyricsEnabled")` would,
// and would read a value frozen at the update. No Swift file in the app names
// a moved key as a string, except the few that still have to, listed here.
// The files are read as they are, comments included: no file may spell one.

/// Moved key names a file may still spell, and why.
private let permittedLiterals: [String: Set<String>] = [
    // The two values the app still writes into sharedDefaults, the suite
    // LyricsXHelper reads under these names.
    "LyricsXPackage/Sources/LyricsAppCore/Runtime/RuntimeDefaultsKeys.swift": ["LaunchAndQuitWithPlayer", "PreferredPlayerIndex"],
    // Runs before the settings migration and writes the old domain, which the
    // migration then copies from.
    "LyricsXPackage/Sources/LyricsAppCore/Services/UserDefaultsMigrator.swift": ["LyricsSourceOrderingMode"],
    // Reads the legacy translation engine key during one-shot Settings.json migration.
    "LyricsXPackage/Sources/LyricsSettings/SettingsMigration.swift": ["LyricsTranslationEngine"],
]

/// The migration table itself defines `LegacySettingsKey.all`.
private let migrationTableRelativePaths: Set<String> = [
    "LyricsXPackage/Sources/LyricsSettings/LegacySettingsKey.swift",
]

@Test
func noMovedKeyIsReadThroughUserDefaults() throws {
    let movedKeyNames = LegacySettingsKey.all.map(\.name)
    let scannedRoots = [
        ApplicationSource.repositoryURL.appending(path: "LyricsX", directoryHint: .isDirectory),
        ApplicationSource.repositoryURL.appending(path: "LyricsXPackage/Sources", directoryHint: .isDirectory),
    ]

    var findings: [String] = []
    var scannedFileCount = 0
    for rootDirectoryURL in scannedRoots {
        let enumerator = try #require(FileManager.default.enumerator(at: rootDirectoryURL, includingPropertiesForKeys: nil))
        for case let fileURL as URL in enumerator where fileURL.pathExtension == "swift" {
            let relativePath = String(fileURL.path.dropFirst(ApplicationSource.repositoryURL.path.count + 1))
            if migrationTableRelativePaths.contains(relativePath) {
                continue
            }
            scannedFileCount += 1
            let source = try String(contentsOf: fileURL, encoding: .utf8)
            let permitted = permittedLiterals[relativePath] ?? []
            for name in movedKeyNames where !permitted.contains(name) && source.contains("\"\(name)\"") {
                findings.append("\(relativePath): \"\(name)\"")
            }
        }
    }

    #expect(scannedFileCount > 100)
    #expect(findings.isEmpty, "moved keys spelled as strings: \(findings)")
}
