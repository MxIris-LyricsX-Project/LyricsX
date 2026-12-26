import Combine
import Foundation
import Testing
import UIFoundationSettings
@testable import LyricsSettings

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

/// Writing into Music is a permission of its own: nobody has it without
/// asking, whoever already lets LyricsX rewrite lyrics files included.
@Test
func writingOffsetsIntoMusicIsOffUntilAsked() throws {
    #expect(Settings.General.default.writeBackOffsetsToEmbeddedLyrics == false)

    let payload = Data("""
    { "general": { "loadLyricsBesideTrack": true, "writeBackToLyricsBesideTrack": true } }
    """.utf8)
    let settings = try JSONDecoder().decode(Settings.self, from: payload)
    #expect(settings.general.writeBackToLyricsBesideTrack)
    #expect(settings.general.writeBackOffsetsToEmbeddedLyrics == false)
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

/// The test above stops at the signal; `AppDelegate` lives in the app target,
/// so this reads its source: at launch it subscribes to the signal and
/// registers or unregisters the helper's login item with each value.
@Test
func appDelegateRegistersTheLoginItemOnEachLaunchAndQuitChange() throws {
    let source = try ApplicationSource.text(of: "LyricsX/Component/AppDelegate.swift")
    let launchBody = try ApplicationSource.functionBody(named: "applicationDidFinishLaunching", in: source)

    let registration = #/settingsSnapshot\.launchAndQuitWithPlayerChanges\s*\.sink \{ (\w+) in\s*HelperLoginItem\.setRegistered\((\w+)\)\s*\}\s*\.store\(in: &settingsObservations\)/#
    let match = try #require(launchBody.firstMatch(of: registration), "applicationDidFinishLaunching does not register the login item on launchAndQuitWithPlayerChanges")
    #expect(match.output.1 == match.output.2, "the login item is registered with something other than the published value")
}

/// The sidebar page writes the saving folder's path under its menu, both
/// against the row's trailing edge like every other control. The path is
/// outside the `LabeledContent`, which moves its content below the label when
/// that is too wide, as a long path makes it. And the path takes no width of
/// its own: in a frame wider than the text, the text would leave that edge.
/// The views are in the app target, so this reads their sources.
@Test
func theSavingPathSitsUnderItsMenuAtTheTrailingEdge() throws {
    let page = try ApplicationSource.text(of: "LyricsX/Settings/Pages/GeneralSettingsPage.swift")
    #expect(
        page.firstMatch(of: /VStack\(alignment: \.trailing, spacing: \d+\) \{\s*LabeledContent\("Lyrics saving path:"\) \{\s*LyricsSavingLocationPicker\(\)\s*\}\s*LyricsSavingPathText\(\)\s*\}/) != nil,
        "the path is not under the menu at the row's trailing edge"
    )
    let pathText = try ApplicationSource.text(of: "LyricsX/Settings/Controls/LyricsSavingPathText.swift")
    #expect(!pathText.contains(".frame("), "the path takes a width of its own")
}

/// The page works the saving menu and the path under it out on every update,
/// each in a control of its own. Resolving the folder's security-scoped
/// bookmark is file system work, so each control resolves it through a
/// `BookmarkResolutionCache` keyed by the stored bookmark — once per
/// bookmark, as the old pane resolved it once — and never through
/// `lyricsCustomSavingPath`, which resolves on each read. The cache is the one
/// that never renews the bookmark (`LyricsCustomSavingDirectoryTests`): the
/// page observes the bookmark, so renewing it there would write, update the
/// page and resolve again. The page is in the app target, so this reads its
/// source.
@Test(arguments: ["LyricsSavingLocationPicker", "LyricsSavingPathText"])
func theGeneralPageResolvesTheSavingFolderOncePerBookmarkWithoutRenewingIt(control: String) throws {
    let source = try ApplicationSource.text(of: "LyricsX/Settings/Controls/\(control).swift")
    #expect(source.firstMatch(of: /lyricsCustomSavingPath(?!\w)/) == nil, "the page resolves the bookmark on every read")
    #expect(source.firstMatch(of: /directoryURL\(resolving:/) == nil, "the page resolves the bookmark through what renews it")
    #expect(
        source.firstMatch(of: /@State\s+private var (\w+) = BookmarkResolutionCache<URL>\.lyricsCustomSavingDirectory\(\)/) != nil,
        "the page does not keep the bookmark cache that never renews the folder's bookmark"
    )
    #expect(
        source.firstMatch(of: /\.resolution\(of: general\.lyricsCustomSavingPathBookmark\)/) != nil,
        "the cache is not keyed by the stored bookmark"
    )
}
