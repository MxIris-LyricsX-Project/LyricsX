import AppKit
import Foundation
import LyricsXFoundation
import Testing
import UIFoundationSettings
@testable import LyricsXSettings

// The first launch after the update finds no `Settings.json` and copies what
// the user had set from the app's `UserDefaults` domain. These drive
// `SettingsAccess.load(legacyDefaults:legacyDomainName:)` against a file of
// their own, the way the app will call it at launch.

@Test @MainActor
func migrationCopiesOnlyValuesTheUserSet() throws {
    let bookmark = Data([0x62, 0x6F, 0x6F, 0x6B])
    let fixture = try MigrationFixture(domain: [
        "GlobalLyricsOffset": -250,
        "DesktopLyricsEnabled": false,
        "LyricsFilterKeys": ["作词", "/\\d{8}"],
        "AppleMusicStorefront": "jp",
        "LyricsPriorityWindow": 8.5,
        "LyricsCustomSavingPathBookmark": bookmark,
        // Keys that stay in UserDefaults: not the migration's to copy.
        "NoSearchingTrackIds": ["track"],
        "AppleMusicLyricsWindowPinned": true,
    ])
    defer { fixture.cleanUp() }
    let settings = fixture.makeSettings()

    let result = fixture.load(into: settings)

    #expect(result == .migrated(copiedKeyCount: 6, skippedKeys: []))
    var expected = SettingsSnapshot()
    expected.general.globalLyricsOffset = -250
    expected.desktopLyrics.desktopLyricsEnabled = false
    expected.filter.lyricsFilterKeys = ["作词", "/\\d{8}"]
    expected.lyricsSources.appleMusicStorefront = "jp"
    expected.lyricsSources.lyricsPriorityWindow = 8.5
    expected.general.lyricsCustomSavingPathBookmark = bookmark
    // Everything the user never set keeps the model's default, in the model
    // and in the snapshot background readers see.
    #expect(SettingsSnapshot(settings.current) == expected)
    #expect(settings.snapshot.current == expected)
}

@Test @MainActor
func colourBytesAreCopiedUnchanged() throws {
    let calibrated = try legacyArchive(of: NSColor(calibratedRed: 0.2, green: 0.4, blue: 0.6, alpha: 0.8))
    let catalog = try legacyArchive(of: .controlAccentColor)
    let displayP3 = try legacyArchive(of: NSColor(displayP3Red: 1, green: 0.1, blue: 0.3, alpha: 1))
    let fixture = try MigrationFixture(domain: [
        "DesktopLyricsColor": calibrated,
        "LyricsWindowHighlightColor": catalog,
        "MenuBarKaraokeProgressColor": displayP3,
    ])
    defer { fixture.cleanUp() }
    let settings = fixture.makeSettings()

    let result = fixture.load(into: settings)

    #expect(result == .migrated(copiedKeyCount: 3, skippedKeys: []))
    #expect(settings.desktopLyrics.desktopLyricsColor.archivedData == calibrated)
    #expect(settings.lyricsWindow.lyricsWindowHighlightColor.archivedData == catalog)
    #expect(settings.menuBar.menuBarKaraokeProgressColor?.archivedData == displayP3)
    // And the bytes survive the file.
    let stored = try #require(try fixture.storedSettings())
    #expect(stored.desktopLyrics.desktopLyricsColor.archivedData == calibrated)
    #expect(stored.menuBar.menuBarKaraokeProgressColor?.archivedData == displayP3)
}

@Test @MainActor
func anIntegerStoredAsAStringIsMigrated() throws {
    let fixture = try MigrationFixture(domain: [
        // What the old UserDefaults.plist registered, and a user could have
        // ended up with stored.
        "LyricsWindowFontSize": "15",
        "GlobalLyricsOffset": "-120",
        "ChineseConversionIndex": "two",
    ])
    defer { fixture.cleanUp() }
    let settings = fixture.makeSettings()

    let result = fixture.load(into: settings)

    #expect(result == .migrated(copiedKeyCount: 2, skippedKeys: ["ChineseConversionIndex"]))
    #expect(settings.lyricsWindow.lyricsWindowFontSize == 15)
    #expect(settings.general.globalLyricsOffset == -120)
    #expect(settings.general.chineseConversionIndex == Settings.General.default.chineseConversionIndex)
}

struct EngineMigrationCase: Sendable, CustomTestStringConvertible {
    let storedEngine: String?
    let legacyAITranslationEnabled: Bool?
    let expectedEngine: String?

    var testDescription: String {
        "engine \(storedEngine ?? "unset"), AI switch \(legacyAITranslationEnabled.map(String.init) ?? "unset")"
    }
}

/// Before the engine choice there was only the AI switch; someone who had it
/// on and never picked an engine keeps AI translation.
@Test(arguments: [
    EngineMigrationCase(storedEngine: nil, legacyAITranslationEnabled: true, expectedEngine: "ai"),
    EngineMigrationCase(storedEngine: nil, legacyAITranslationEnabled: false, expectedEngine: "off"),
    EngineMigrationCase(storedEngine: "system", legacyAITranslationEnabled: true, expectedEngine: "system"),
    EngineMigrationCase(storedEngine: "off", legacyAITranslationEnabled: true, expectedEngine: "off"),
    EngineMigrationCase(storedEngine: nil, legacyAITranslationEnabled: nil, expectedEngine: nil),
])
@MainActor
func anEngineNeverChosenFollowsTheOldAISwitch(_ migrationCase: EngineMigrationCase) throws {
    var domain: [String: Any] = [:]
    domain["LyricsTranslationEngine"] = migrationCase.storedEngine
    domain["AILyricsTranslationEnabled"] = migrationCase.legacyAITranslationEnabled
    let fixture = try MigrationFixture(domain: domain)
    defer { fixture.cleanUp() }
    let settings = fixture.makeSettings()

    _ = fixture.load(into: settings)

    #expect(settings.translation.lyricsTranslationEngine == migrationCase.expectedEngine)
    #expect(try fixture.storedSettings()?.translation.lyricsTranslationEngine == migrationCase.expectedEngine)
}

/// The settings module carries its own copy of the rule rather than depend on
/// `LyricsXFoundation` (and through it LyricsKit and MusicPlayer). The engine
/// it stores has to be the one `LyricsTranslationEnginePolicy` would have
/// picked from the old values, for every combination of them, whether or not
/// System Translation is available.
@Test(arguments: [nil, "off", "system", "ai", "an engine from a later build"] as [String?], [nil, true, false] as [Bool?])
func theEngineRuleMatchesLyricsTranslationEnginePolicy(storedValue: String?, legacyAITranslationEnabled: Bool?) {
    let migratedValue = SettingsMigration.translationEngine(
        storedValue: storedValue,
        legacyAITranslationEnabled: legacyAITranslationEnabled
    )

    for isSystemTranslationAvailable in [true, false] {
        let engineBefore = LyricsTranslationEnginePolicy.engine(
            storedValue: storedValue,
            legacyAITranslationEnabled: legacyAITranslationEnabled ?? false,
            isSystemTranslationAvailable: isSystemTranslationAvailable
        )
        // After the move the old switch is no longer written, so the stored
        // engine alone has to select the same one.
        let engineAfter = LyricsTranslationEnginePolicy.engine(
            storedValue: migratedValue,
            legacyAITranslationEnabled: false,
            isSystemTranslationAvailable: isSystemTranslationAvailable
        )
        #expect(engineAfter == engineBefore, "System Translation available: \(isSystemTranslationAvailable)")
    }
    if legacyAITranslationEnabled != nil {
        // Once the switch was ever set, the engine is pinned rather than left
        // for a switch nothing writes any more.
        #expect(migratedValue != nil)
    }
}

@Test
func theEngineRuleKnowsEveryEngine() {
    #expect(SettingsMigration.translationEngineRawValues == Set(LyricsTranslationEngine.allCases.map(\.rawValue)))
}

@Test @MainActor
func aMismatchedTypeIsSkippedAndLogged() throws {
    let fixture = try MigrationFixture(domain: [
        "DesktopLyricsEnabled": "yes",
        "DesktopLyricsColor": Data("not a colour".utf8),
        "LyricsFilterKeys": [1, 2],
        "AppleMusicLanguage": 5,
        "GlobalLyricsOffset": 40,
    ])
    defer { fixture.cleanUp() }
    let settings = fixture.makeSettings()

    let result = fixture.load(into: settings)

    #expect(result == .migrated(
        copiedKeyCount: 1,
        skippedKeys: ["DesktopLyricsEnabled", "DesktopLyricsColor", "LyricsFilterKeys", "AppleMusicLanguage"]
    ))
    #expect(settings.desktopLyrics.desktopLyricsEnabled == Settings.DesktopLyrics.default.desktopLyricsEnabled)
    #expect(settings.desktopLyrics.desktopLyricsColor == Settings.DesktopLyrics.default.desktopLyricsColor)
    #expect(settings.filter.lyricsFilterKeys == Settings.Filter.default.lyricsFilterKeys)
    #expect(settings.lyricsSources.appleMusicLanguage == nil)
    #expect(settings.general.globalLyricsOffset == 40)

    // Each skip is logged. (The default logger is `#log`; reading it back
    // from the log store takes seconds, so the migration is asked directly
    // whom it tells.)
    var loggedKeys: [String] = []
    var snapshot = SettingsSnapshot()
    _ = SettingsMigration.migrate(domain: try #require(fixture.currentDomain() as? [String: Any]), into: &snapshot) { key, _ in
        loggedKeys.append(key)
    }
    #expect(loggedKeys == ["DesktopLyricsEnabled", "DesktopLyricsColor", "LyricsFilterKeys", "AppleMusicLanguage"])
}

@Test @MainActor
func noMigrationWhenTheFileExists() throws {
    let fixture = try MigrationFixture(domain: ["GlobalLyricsOffset": 500, "MenuBarLyricsEnabled": true])
    defer { fixture.cleanUp() }
    let stored = Settings()
    stored.general.globalLyricsOffset = 77
    try JSONEncoder().encode(stored).write(to: fixture.settingsFileURL)
    let settings = fixture.makeSettings()

    let result = fixture.load(into: settings)

    #expect(result == .loaded)
    #expect(settings.general.globalLyricsOffset == 77)
    #expect(settings.menuBar.menuBarLyricsEnabled == false)
}

/// The old values stay for a downgrade: the migration reads them and never
/// writes, and neither does saving afterwards.
@Test @MainActor
func userDefaultsAreLeftUntouched() throws {
    let fixture = try MigrationFixture(domain: [
        "GlobalLyricsOffset": 120,
        "AILyricsTranslationEnabled": true,
        "LyricsWindowFontSize": "13",
        "NoSearchingTrackIds": ["track"],
    ])
    defer { fixture.cleanUp() }
    let domainBefore = try #require(fixture.currentDomain())
    let settings = fixture.makeSettings()

    _ = fixture.load(into: settings)
    settings.general.globalLyricsOffset = 600
    settings.flushSynchronously()

    #expect(fixture.currentDomain() == domainBefore)
}

@Test @MainActor
func anUnreadableFileIsMovedAsideAndTheOldValuesMigrated() throws {
    let fixture = try MigrationFixture(domain: ["GlobalLyricsOffset": 300])
    defer { fixture.cleanUp() }
    let unreadableData = Data("{ \"general\": ".utf8)
    try unreadableData.write(to: fixture.settingsFileURL)
    let settings = fixture.makeSettings()

    let result = fixture.load(into: settings)

    guard case .recoveredFromUnreadableFile(let movedTo, let copiedKeyCount) = result else {
        Issue.record("Expected a recovery, got \(result)")
        return
    }
    let keptFileURL = try #require(movedTo)
    #expect(copiedKeyCount == 1)
    #expect(keptFileURL.deletingLastPathComponent().standardizedFileURL == fixture.directoryURL.standardizedFileURL)
    #expect(keptFileURL.lastPathComponent.hasPrefix("Settings.unreadable-"))
    #expect(keptFileURL.pathExtension == "json")
    #expect(try Data(contentsOf: keptFileURL) == unreadableData)
    #expect(try fixture.storedSettings()?.general.globalLyricsOffset == 300)

    // Saving goes on as normal afterwards.
    settings.general.globalLyricsOffset = 310
    settings.flushSynchronously()
    #expect(try fixture.storedSettings()?.general.globalLyricsOffset == 310)
}

/// The file's existence is what marks the migration done, so it is written
/// before `load` returns rather than a second later by auto-save — even when
/// the user had set nothing.
@Test(arguments: [["DesktopLyricsFontSize": 30] as [String: Int], [:]])
@MainActor
func theFileIsWrittenRightAfterMigrating(domain: [String: Int]) throws {
    let fixture = try MigrationFixture(domain: domain)
    defer { fixture.cleanUp() }
    let settings = fixture.makeSettings()

    _ = fixture.load(into: settings)

    let stored = try #require(try fixture.storedSettings())
    #expect(stored.desktopLyrics.desktopLyricsFontSize == (domain["DesktopLyricsFontSize"] ?? 24))
    #expect(fixture.load(into: fixture.makeSettings()) == .loaded)
}
