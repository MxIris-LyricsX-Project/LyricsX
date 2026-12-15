import Combine
import Foundation
import Testing
import UIFoundationSettings
@testable import LyricsXSettings

// What the General page's controls write, through the seams the page uses:
// the player picker edits `Settings.General.preferredPlayerChoice`, "Other…"
// stores the folder its panel returns through
// `LyricsSavingLocationOptions.chooseOtherFolder`, the language menu writes
// what `InterfaceLanguagePolicy` says, and the app registers or unregisters
// its helper login item on each signal of `launchAndQuitWithPlayerChanges`.
// The page itself, `SMAppService` and the real `AppleLanguages` are left to
// the app; no test here touches them.

private let automaticPlayerIndex = -1
private let musicPlayerIndex = 0
private let spotifyPlayerIndex = 1

@MainActor
private func makeSettings() -> SettingsAccess {
    SettingsAccess(store: SettingsStore(defaultValue: Settings(), storage: InMemorySettingsStorage(), autoSaveDelay: .seconds(60)))
}

@Test @MainActor
func choosingAPlayerAppliesPreferredPlayerPolicy() {
    let settings = makeSettings()
    var general = settings.general
    general.preferredPlayerIndex = musicPlayerIndex
    general.launchAndQuitWithPlayer = true
    general.loadLyricsBesideTrack = true
    general.writeBackToLyricsBesideTrack = true
    settings.general = general

    var publishedSnapshots: [Settings.General] = []
    let subscription = settings.snapshot.publisher(for: \.general).dropFirst().sink { publishedSnapshots.append($0) }
    defer { subscription.cancel() }

    // What the page's radio group does when Spotify is clicked.
    settings.general.preferredPlayerChoice = spotifyPlayerIndex

    #expect(settings.general.preferredPlayerIndex == spotifyPlayerIndex)
    #expect(settings.general.loadLyricsBesideTrack == false)
    #expect(settings.general.writeBackToLyricsBesideTrack == false)
    #expect(settings.general.launchAndQuitWithPlayer)
    // One write: no subscriber ever sees Spotify with the beside-track
    // options still on.
    #expect(publishedSnapshots.count == 1)
    #expect(publishedSnapshots.last == settings.general)
    #expect(settings.general.preferredPlayerChoice == spotifyPlayerIndex)

    settings.general.preferredPlayerChoice = automaticPlayerIndex

    #expect(settings.general.preferredPlayerIndex == automaticPlayerIndex)
    #expect(settings.general.launchAndQuitWithPlayer == false)
}

@Test
func otherFolderStoresASecurityScopedBookmark() throws {
    let folderURL = FileManager.default.temporaryDirectory
        .appending(path: "GeneralSettingsPageTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folderURL) }
    var general = Settings.General()

    try LyricsSavingLocationOptions.chooseOtherFolder(folderURL, in: &general)

    let bookmark = try #require(general.lyricsCustomSavingPathBookmark)
    var bookmarkDataIsStale = false
    let resolvedURL = try URL(
        resolvingBookmarkData: bookmark,
        options: [.withSecurityScope],
        bookmarkDataIsStale: &bookmarkDataIsStale
    )
    #expect(resolvedURL.resolvingSymlinksInPath().path == folderURL.resolvingSymlinksInPath().path)
    // Lyrics are saved there from now on, and the menu shows it selected.
    let options = LyricsSavingLocationOptions(storedPopUpIndex: general.lyricsSavingPathPopUpIndex, customFolderURL: resolvedURL)
    #expect(options.selectedOption == .userFolder(resolvedURL))
}

@Test
func aFolderWithoutABookmarkLeavesTheSavingLocationAsItWas() {
    let missingFolderURL = URL(fileURLWithPath: "/GeneralSettingsPageTests-\(UUID().uuidString)", isDirectory: true)
    var general = Settings.General()
    let previousGeneral = general

    #expect(throws: (any Error).self) {
        try LyricsSavingLocationOptions.chooseOtherFolder(missingFolderURL, in: &general)
    }
    #expect(general == previousGeneral)
}

@Test
func languageChoiceWritesAppleLanguages() {
    #expect(InterfaceLanguagePolicy.storedLanguages(forLanguageIdentifier: "ja") == InterfaceLanguageDefaults(
        selectedLanguage: "ja",
        appleLanguages: ["ja"]
    ))
    // Automatic removes both, so the system's language order applies again.
    #expect(InterfaceLanguagePolicy.storedLanguages(forLanguageIdentifier: nil) == InterfaceLanguageDefaults(
        selectedLanguage: nil,
        appleLanguages: nil
    ))
}

@Test
func theLanguageMenuOffersTheLocalizationsWithoutBaseInOrder() {
    let languageIdentifiers = InterfaceLanguagePolicy.languageIdentifiers(
        fromLocalizations: ["zh-Hans", "en", "Base", "ja", "de"]
    )

    #expect(languageIdentifiers == ["de", "en", "ja", "zh-Hans"])
    #expect(InterfaceLanguagePolicy.selectedLanguageIdentifier(storedSelectedLanguage: "ja", among: languageIdentifiers) == "ja")
    // A choice the app no longer offers, or none, shows as Automatic.
    #expect(InterfaceLanguagePolicy.selectedLanguageIdentifier(storedSelectedLanguage: "eo", among: languageIdentifiers) == nil)
    #expect(InterfaceLanguagePolicy.selectedLanguageIdentifier(storedSelectedLanguage: nil, among: languageIdentifiers) == nil)
}

@Test
func eachLanguageIsNamedInItself() {
    #expect(InterfaceLanguagePolicy.displayName(for: "ja") == "日本語")
    #expect(InterfaceLanguagePolicy.displayName(for: "zh-Hans") == "简体中文")
    #expect(InterfaceLanguagePolicy.displayName(for: "zh-Hant") == "繁體中文")
}

@Test @MainActor
func loginItemFollowsLaunchAndQuit() {
    let settings = makeSettings()
    var registrations: [Bool] = []
    let subscription = settings.snapshot.launchAndQuitWithPlayerChanges.sink { registrations.append($0) }
    defer { subscription.cancel() }
    // Nothing on subscribing: launching the app registers nothing.
    #expect(registrations.isEmpty)

    settings.general.preferredPlayerChoice = musicPlayerIndex
    settings.general.launchAndQuitWithPlayer = true
    #expect(registrations == [true])

    // Spotify keeps launch-and-quit on; other General settings change nothing.
    settings.general.preferredPlayerChoice = spotifyPlayerIndex
    settings.general.hideMenuBarItems = true
    #expect(registrations == [true])

    // Automatic turns launch-and-quit off, and with it the login item, which
    // the old pane left registered.
    settings.general.preferredPlayerChoice = automaticPlayerIndex
    #expect(registrations == [true, false])
}
