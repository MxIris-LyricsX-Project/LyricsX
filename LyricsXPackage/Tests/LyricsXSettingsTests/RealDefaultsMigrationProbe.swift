import Foundation
import Testing
@testable import LyricsXSettings

// Migrates a real installation's settings: a `defaults export` of the app's
// domain, read as the dictionary `persistentDomain(forName:)` returns. Every
// moved key it holds has to come out of the migration as the value it went
// in as, both from the migration itself and from a launch's load. Runs only
// when pointed at an export:
//
//     defaults export dev.JH.LyricsX /tmp/settings-domain.plist
//     LYRICSX_SETTINGS_MIGRATION_DOMAIN=/tmp/settings-domain.plist \
//         swift test --filter "LyricsXSettingsTests.realDefaults"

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

// The same export, loaded the way the app loads it at launch: through
// `SettingsAccess.load` from a defaults domain, into a `Settings.json` of the
// probe's own. Every moved key the export holds has to read back as the
// value `UserDefaults` held from the model the settings pages bind to, from
// the snapshot the rest of the app reads, and from the file that was written.
@MainActor
@Test(.enabled(if: exportedDomainPath != nil, "set LYRICSX_SETTINGS_MIGRATION_DOMAIN to a `defaults export` plist"))
func realDefaultsLoadProbe() throws {
    let exportURL = URL(filePath: try #require(exportedDomainPath))
    let data = try Data(contentsOf: exportURL)
    let domain = try #require(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])

    let fixture = try MigrationFixture(domain: domain)
    defer { fixture.cleanUp() }
    let settings = fixture.makeSettings()
    let result = fixture.load(into: settings)
    guard case .migrated(_, let skippedKeys) = result else {
        Issue.record("loading an export with no Settings.json beside it did not migrate: \(result)")
        return
    }
    #expect(skippedKeys.isEmpty)

    let storedSettings = try #require(try fixture.storedSettings(), "the migration wrote no Settings.json")
    let readings: [(reader: String, snapshot: SettingsSnapshot)] = [
        ("model", SettingsSnapshot(settings.current)),
        ("snapshot", settings.snapshot.current),
        ("file", SettingsSnapshot(storedSettings)),
    ]
    var mismatches: [String] = []
    var comparedKeyCount = 0
    for key in LegacySettingsKey.all {
        guard let storedValue = domain[key.name] else { continue }
        comparedKeyCount += 1
        for reading in readings {
            let loadedValue = key.legacyValue(reading.snapshot)
            if !isUnchanged(storedValue, migratedValue: loadedValue) {
                mismatches.append("\(key.name) (\(reading.reader)): stored \(storedValue), loaded \(loadedValue.map { "\($0)" } ?? "nil")")
            }
        }
    }
    print("load: \(exportURL.lastPathComponent), result \(result), \(comparedKeyCount) moved keys compared in the model, the snapshot and the file")
    print("load mismatches: \(mismatches.count)")
    for mismatch in mismatches {
        print("  \(mismatch)")
    }
    #expect(comparedKeyCount > 0, "the export holds none of the moved keys")
    #expect(mismatches.isEmpty)
}
