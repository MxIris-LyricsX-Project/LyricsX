import Foundation
import Testing
import UIFoundationSettings
@testable import LyricsXSettings

/// A write two levels deep (`settings.branch.field = …`) has to reach storage
/// through the store's own auto-save, which only fires because branches are
/// structs. A round-trip `Codable` test would pass with class branches too.
@Test @MainActor
func aNestedWriteReachesStorage() async throws {
    let storage = InMemorySettingsStorage()
    let store = SettingsStore(defaultValue: Settings(), storage: storage, autoSaveDelay: .milliseconds(40))
    let settings = SettingsAccess(store: store)

    settings.desktopLyrics.desktopLyricsEnabled = false
    settings.general.globalLyricsOffset = 250

    let reachedStorage = await pollUntil(timeout: .seconds(2)) {
        guard let stored = try? storage.decodedSettings() else { return false }
        return stored.desktopLyrics.desktopLyricsEnabled == false && stored.general.globalLyricsOffset == 250
    }
    #expect(reachedStorage)
}

@Test @MainActor
func flushSynchronouslyWritesBeforeItReturns() throws {
    let storage = InMemorySettingsStorage()
    // A delay no test waits out: only the flush can have written.
    let store = SettingsStore(defaultValue: Settings(), storage: storage, autoSaveDelay: .seconds(60))
    let settings = SettingsAccess(store: store)

    settings.menuBar.menuBarLyricsEnabled = true
    settings.flushSynchronously()

    #expect(try storage.decodedSettings()?.menuBar.menuBarLyricsEnabled == true)
}

/// An older file — or one written before a field existed — leaves out keys;
/// each one it leaves out takes its default, and the ones it has are kept.
@Test
func aFileMissingKeysDecodesWithDefaults() throws {
    let payload = Data("""
    {
        "desktopLyrics": { "desktopLyricsFontSize": 30 },
        "lab": {},
        "someBranchFromALaterBuild": { "anything": true }
    }
    """.utf8)

    let settings = try JSONDecoder().decode(Settings.self, from: payload)

    var expectedDesktopLyrics = Settings.DesktopLyrics.default
    expectedDesktopLyrics.desktopLyricsFontSize = 30
    #expect(settings.desktopLyrics == expectedDesktopLyrics)
    #expect(settings.lab == .default)
    #expect(settings.general == .default)
    #expect(settings.lyricsWindow == .default)
    #expect(settings.menuBar == .default)
    #expect(settings.filter == .default)
    #expect(settings.lyricsSources == .default)
    #expect(settings.translation == .default)
}

@Test
func aColourSurvivesTheFileUnchanged() throws {
    var settings = Settings.MenuBar.default
    settings.menuBarKaraokeProgressColor = ArchivedColor(.systemPink)

    let decoded = try JSONDecoder().decode(Settings.MenuBar.self, from: JSONEncoder().encode(settings))

    #expect(decoded.menuBarKaraokeProgressColor?.archivedData == settings.menuBarKaraokeProgressColor?.archivedData)
    #expect(decoded.menuBarKaraokeProgressColor?.color == .systemPink)
}

@Test
func aProcessWithoutABundleIdentifierKeepsOutOfTheAppsDirectories() {
    let directoryName = Settings.applicationDirectoryName(bundleIdentifier: nil)
    #expect(directoryName != "com.JH.LyricsX")
    #expect(directoryName != "dev.JH.LyricsX")
    #expect(Settings.applicationDirectoryName(bundleIdentifier: "dev.JH.LyricsX") == "dev.JH.LyricsX")
}
