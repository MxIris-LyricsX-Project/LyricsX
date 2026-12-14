import Foundation
import Testing
@testable import LyricsXSettings

// Migrates a real installation's settings: a `defaults export` of the app's
// domain, read as the dictionary `persistentDomain(forName:)` returns. Every
// moved key it holds has to come out of the migration as the value it went
// in as. Runs only when pointed at an export:
//
//     defaults export dev.JH.LyricsX /tmp/settings-domain.plist
//     LYRICSX_SETTINGS_MIGRATION_DOMAIN=/tmp/settings-domain.plist \
//         swift test --filter RealDefaultsMigrationProbe

private let exportedDomainPath = ProcessInfo.processInfo.environment["LYRICSX_SETTINGS_MIGRATION_DOMAIN"]

/// Whether `migratedValue` is what `UserDefaults` held. An integer stored as
/// a string (the old registered `LyricsWindowFontSize`) matches its number.
private func isUnchanged(_ storedValue: Any, migratedValue: Any?) -> Bool {
    if let string = storedValue as? String, let number = migratedValue as? NSNumber, Int(string) != nil {
        return Int(string.trimmingCharacters(in: .whitespaces)) == number.intValue
    }
    return (storedValue as AnyObject).isEqual(migratedValue)
}

@Test(.enabled(if: exportedDomainPath != nil, "set LYRICSX_SETTINGS_MIGRATION_DOMAIN to a `defaults export` plist"))
func realDefaultsMigrationProbe() throws {
    let exportURL = URL(filePath: try #require(exportedDomainPath))
    let data = try Data(contentsOf: exportURL)
    let domain = try #require(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])

    var snapshot = SettingsSnapshot()
    let outcome = SettingsMigration.migrate(domain: domain, into: &snapshot)

    var mismatches: [String] = []
    for key in LegacySettingsKey.all {
        guard let storedValue = domain[key.name] else { continue }
        let migratedValue = key.legacyValue(snapshot)
        guard isUnchanged(storedValue, migratedValue: migratedValue) else {
            mismatches.append("\(key.name): stored \(storedValue), migrated \(migratedValue.map { "\($0)" } ?? "nil")")
            continue
        }
    }
    // An engine nobody chose is the one the old switch selected.
    if domain["LyricsTranslationEngine"] == nil {
        let expectedEngine = SettingsMigration.translationEngine(
            storedValue: nil,
            legacyAITranslationEnabled: (domain["AILyricsTranslationEnabled"] as? NSNumber)?.boolValue
        )
        if snapshot.translation.lyricsTranslationEngine != expectedEngine {
            mismatches.append("LyricsTranslationEngine: expected \(expectedEngine ?? "nil"), migrated \(snapshot.translation.lyricsTranslationEngine ?? "nil")")
        }
    }

    let movedKeysPresent = LegacySettingsKey.all.filter { domain[$0.name] != nil }.count
    print("domain: \(exportURL.lastPathComponent), \(domain.count) keys, \(movedKeysPresent) of them moved keys")
    print("copied: \(outcome.copiedKeys.count)")
    print("skipped: \(outcome.skippedKeys)")
    print("engine: \(snapshot.translation.lyricsTranslationEngine ?? "nil") (stored \(domain["LyricsTranslationEngine"].map { "\($0)" } ?? "nil"), AI switch \(domain["AILyricsTranslationEnabled"].map { "\($0)" } ?? "nil"))")
    print("mismatches: \(mismatches.count)")
    for mismatch in mismatches {
        print("  \(mismatch)")
    }
    #expect(mismatches.isEmpty)
    #expect(outcome.skippedKeys.isEmpty)
}

// The same export, migrated the way the app does it — through SettingsAccess.load
// from a defaults domain — and read back through the Cocoa Bindings proxy under
// the old key names: every bound key the export holds must read back as the
// value UserDefaults held, which is what the preferences window shows.
@MainActor
@Test(.enabled(if: exportedDomainPath != nil, "set LYRICSX_SETTINGS_MIGRATION_DOMAIN to a `defaults export` plist"))
func realDefaultsBindingReadBackProbe() throws {
    let exportURL = URL(filePath: try #require(exportedDomainPath))
    let data = try Data(contentsOf: exportURL)
    let domain = try #require(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])

    let fixture = try MigrationFixture(domain: domain)
    defer { fixture.cleanUp() }
    let settings = fixture.makeSettings()
    let result = fixture.load(into: settings)

    var mismatches: [String] = []
    var comparedKeyCount = 0
    for bindingKey in SettingsBindingKey.allCases {
        guard let storedValue = domain[bindingKey.rawValue] else { continue }
        comparedKeyCount += 1
        let boundValue = settings.bindingValues.value(forKey: bindingKey.rawValue)
        if !isUnchanged(storedValue, migratedValue: boundValue) {
            mismatches.append("\(bindingKey.rawValue): stored \(storedValue), bound \(boundValue.map { "\($0)" } ?? "nil")")
        }
    }
    print("binding read-back: \(exportURL.lastPathComponent), load result \(result), \(comparedKeyCount) bound keys compared")
    print("binding mismatches: \(mismatches.count)")
    for mismatch in mismatches {
        print("  \(mismatch)")
    }
    #expect(mismatches.isEmpty)
}
