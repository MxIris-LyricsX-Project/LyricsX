import Dependencies
import Foundation
import LyricsAppCore
import LyricsFoundation
import LyricsSettings
import Testing

@Suite("UserDefaultsMigrator & Lyrics.filtrate")
struct UserDefaultsMigratorAndFilterTests {
    private func makeIsolatedDefaults() throws -> (UserDefaults, String) {
        let suiteName = "LyricsAppCoreTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        return (defaults, suiteName)
    }

    @Test("migrateSourceOrderingModeIfNeeded maps legacy priority boolean to ordering mode once")
    func migratesLegacySourcePriorityBoolean() throws {
        let (trueDefaults, trueSuite) = try makeIsolatedDefaults()
        defer { trueDefaults.removePersistentDomain(forName: trueSuite) }
        trueDefaults.set(true, forKey: UserDefaults.DefaultsKeys.lyricsSourcePriorityEnabled.key)

        let trueMigrator = UserDefaultsMigrator(bundleIdentifier: "test.bundle", userDefaults: trueDefaults)
        trueMigrator.migrateSourceOrderingModeIfNeeded()
        #expect(trueDefaults.object(forKey: "LyricsSourceOrderingMode") as? Int == LyricsSourceOrderingMode.sourceFirst.rawValue)

        let (falseDefaults, falseSuite) = try makeIsolatedDefaults()
        defer { falseDefaults.removePersistentDomain(forName: falseSuite) }
        falseDefaults.set(false, forKey: UserDefaults.DefaultsKeys.lyricsSourcePriorityEnabled.key)

        let falseMigrator = UserDefaultsMigrator(bundleIdentifier: "test.bundle", userDefaults: falseDefaults)
        falseMigrator.migrateSourceOrderingModeIfNeeded()
        #expect(falseDefaults.object(forKey: "LyricsSourceOrderingMode") as? Int == LyricsSourceOrderingMode.qualityOnly.rawValue)
    }

    @Test("Lyrics.filtrate matches literal keywords with metacharacters and regex patterns via NSRegularExpression")
    func filtrateFiltersLiteralAndRegexLines() throws {
        var snapshot = SettingsSnapshot()
        snapshot.filter.lyricsFilterEnabled = true
        snapshot.filter.lyricsFilterKeys = ["(Chorus) [1]", "/^Ad:\\s*\\d+"]

        try withDependencies {
            $0.settingsSnapshot = SettingsSnapshotReader(snapshot)
        } operation: {
            let lyrics = try #require(Lyrics("""
            [00:01.00]Intro (Chorus) [1]
            [00:02.00]Ad: 42
            [00:03.00]Keep this line
            """))
            lyrics.filtrate()
            #expect(lyrics.lines.map(\.enabled) == [false, false, true])
        }
    }

    @Test("Lyrics.filtrate leaves all lines enabled when filter switch is off")
    func filtrateDisabledKeepsAllLines() throws {
        var snapshot = SettingsSnapshot()
        snapshot.filter.lyricsFilterEnabled = false
        snapshot.filter.lyricsFilterKeys = ["Drop"]

        try withDependencies {
            $0.settingsSnapshot = SettingsSnapshotReader(snapshot)
        } operation: {
            let lyrics = try #require(Lyrics("[00:01.00]Drop me"))
            lyrics.filtrate()
            #expect(lyrics.lines.map(\.enabled) == [true])
        }
    }
}
