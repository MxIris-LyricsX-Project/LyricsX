import Combine
import Foundation
import Testing
import UIFoundationSettings
@testable import LyricsXSettings

// The settings window comes in two styles: the sidebar of ten pages (the
// default) and the classic toolbar of the old window's six panes. The style is
// a setting like any other, kept in `Settings.json`; a file from before it
// existed, or from a later build with a style this one does not know, opens
// the sidebar. Switching keeps the user on the page that holds the same
// settings, through `SettingsWindowPageMapping`.

@MainActor
private func makeSettings() -> SettingsAccess {
    SettingsAccess(store: SettingsStore(defaultValue: Settings(), storage: InMemorySettingsStorage(), autoSaveDelay: .seconds(60)))
}

// MARK: - The setting

@Test
func settingsWindowStyleDefaultsToSidebar() {
    #expect(Settings.General.default.settingsWindowStyle == .sidebar)
    #expect(Settings().general.settingsWindowStyle == .sidebar)
    #expect(SettingsSnapshot().general.settingsWindowStyle == .sidebar)
}

/// Every `Settings.json` written before the style existed has a general branch
/// without it; the branch keeps its other values and the window opens as a
/// sidebar.
@Test
func aFileWithoutTheStyleReadsAsSidebar() throws {
    let payload = Data("""
    { "general": { "globalLyricsOffset": 250, "strictSearchEnabled": true } }
    """.utf8)

    let settings = try JSONDecoder().decode(Settings.self, from: payload)

    #expect(settings.general.settingsWindowStyle == .sidebar)
    #expect(settings.general.globalLyricsOffset == 250)
    #expect(settings.general.strictSearchEnabled == true)
}

/// A style a later build wrote — or anything that is not a style — reads as
/// the sidebar, and only the style: the user's other general settings keep
/// their values. The style reads so wherever it is decoded, not only through
/// the field's `@Default`.
@Test(arguments: [#""cards""#, #""""#, "3", "null", #"{ "style": "toolbar" }"#])
func anUnknownStyleReadsAsSidebar(storedStyle: String) throws {
    let payload = Data("""
    { "general": { "globalLyricsOffset": 250, "settingsWindowStyle": \(storedStyle) } }
    """.utf8)

    let settings = try JSONDecoder().decode(Settings.self, from: payload)

    #expect(settings.general.settingsWindowStyle == .sidebar)
    #expect(settings.general.globalLyricsOffset == 250, "the rest of the general branch was reset")
    #expect(try JSONDecoder().decode(SettingsWindowStyle.self, from: Data(storedStyle.utf8)) == .sidebar)
}

@Test(arguments: SettingsWindowStyle.allCases)
func aKnownStyleSurvivesTheFile(style: SettingsWindowStyle) throws {
    var general = Settings.General.default
    general.settingsWindowStyle = style

    let encoded = try JSONEncoder().encode(general)
    let storedStyle = try #require(try JSONSerialization.jsonObject(with: encoded) as? [String: Any])["settingsWindowStyle"]

    #expect(storedStyle as? String == style.rawValue)
    #expect(try JSONDecoder().decode(Settings.General.self, from: encoded).settingsWindowStyle == style)
}

/// `AppDelegate` rebuilds the window on each value: nothing on subscribing
/// (the window at launch is already in the stored style), nothing for a write
/// that leaves the style as it was.
@Test @MainActor
func settingsWindowStyleChangesSendsEachChangeOnly() {
    let settings = makeSettings()
    var receivedStyles: [SettingsWindowStyle] = []
    let subscription = settings.snapshot.settingsWindowStyleChanges.sink { receivedStyles.append($0) }
    defer { subscription.cancel() }
    #expect(receivedStyles.isEmpty)

    settings.general.settingsWindowStyle = .toolbar
    settings.general.settingsWindowStyle = .toolbar
    settings.general.globalLyricsOffset = 100
    settings.general.settingsWindowStyle = .sidebar

    #expect(receivedStyles == [.toolbar, .sidebar])
}

// MARK: - Pages of the two styles

@Test
func classicPanesAreTheOldWindowsTabsInOrder() {
    #expect(ClassicSettingsPaneIdentifier.allCases.map(\.rawValue) == ["general", "display", "shortcut", "filter", "lab", "source"])
}

/// The proposal's table: the classic pane each sidebar page's settings are in.
@Test(arguments: [
    (SettingsPageIdentifier.general, ClassicSettingsPaneIdentifier.general),
    (.desktopLyrics, .display),
    (.lyricsWindow, .display),
    (.menuBar, .lab),
    (.shortcuts, .shortcut),
    (.lyricsSources, .source),
    (.filter, .filter),
    (.translation, .lab),
    (.appleMusic, .lab),
    (.lab, .lab),
])
func everySidebarPageHasAClassicPane(page: SettingsPageIdentifier, pane: ClassicSettingsPaneIdentifier) {
    #expect(SettingsWindowPageMapping.classicPane(holding: page) == pane)
}

/// A classic pane switched back to the sidebar opens the sidebar page named
/// after it (Lab opens Lab), or Desktop Lyrics for Display.
@Test(arguments: [
    (ClassicSettingsPaneIdentifier.general, SettingsPageIdentifier.general),
    (.display, .desktopLyrics),
    (.shortcut, .shortcuts),
    (.filter, .filter),
    (.lab, .lab),
    (.source, .lyricsSources),
])
func everyClassicPaneLeadsBackToASidebarPage(pane: ClassicSettingsPaneIdentifier, page: SettingsPageIdentifier) {
    #expect(SettingsWindowPageMapping.sidebarPage(for: pane) == page)
    #expect(SettingsWindowPageMapping.classicPane(holding: page) == pane, "the pane leads back to a page it does not hold")
}

/// Switching styles twice puts the user back on the pane they left, and a
/// sidebar page switched there and back lands on a page of the same pane.
@Test
func aPaneMappedBackAndForthStaysTheSame() {
    for pane in ClassicSettingsPaneIdentifier.allCases {
        let page = SettingsWindowPageMapping.sidebarPage(for: pane)
        #expect(SettingsWindowPageMapping.classicPane(holding: page) == pane, "\(pane)")
    }
    for page in SettingsPageIdentifier.allCases {
        let pane = SettingsWindowPageMapping.classicPane(holding: page)
        let pageBack = SettingsWindowPageMapping.sidebarPage(for: pane)
        #expect(SettingsWindowPageMapping.classicPane(holding: pageBack) == pane, "\(page)")
    }
    #expect(Set(SettingsPageIdentifier.allCases.map(SettingsWindowPageMapping.classicPane(holding:))) == Set(ClassicSettingsPaneIdentifier.allCases))
}

/// The Debug launch argument `-LyricsXOpenSettingsPage` takes the id of a
/// page of either style, and the window, in whichever style, opens on the
/// page holding the same settings.
@Test
func theLaunchArgumentNamesAPageOfEitherStyle() {
    for page in SettingsPageIdentifier.allCases {
        #expect(SettingsWindowPageMapping.page(named: page.rawValue) == page)
    }
    for pane in ClassicSettingsPaneIdentifier.allCases {
        let page = SettingsWindowPageMapping.page(named: pane.rawValue)
        #expect(page.map(SettingsWindowPageMapping.classicPane(holding:)) == pane, "\(pane)")
    }
    #expect(SettingsWindowPageMapping.page(named: "preferences") == nil)
    #expect(SettingsWindowPageMapping.page(named: "") == nil)
}
