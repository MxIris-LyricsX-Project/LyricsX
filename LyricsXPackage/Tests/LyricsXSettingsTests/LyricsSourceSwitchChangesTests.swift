import Combine
import Foundation
import LyricsXFoundation
import Testing
import UIFoundationSettings
@testable import LyricsXSettings

// A lyrics source switched off is never created for the search, so switching
// one on or off has to rebuild the app's lyrics manager. `AppController`
// rebuilds it on each signal of `lyricsSourceSwitchChanges`; the Lyrics
// Sources page only writes the switches. Reordering sends nothing: ranking
// reads the order each time it compares two candidates.

@MainActor
private func makeSettings() -> SettingsAccess {
    SettingsAccess(store: SettingsStore(defaultValue: Settings(), storage: InMemorySettingsStorage(), autoSaveDelay: .seconds(60)))
}

@Test @MainActor
func togglingASourceRebuildsTheLyricsManager() {
    let settings = makeSettings()
    var rebuildCount = 0
    let subscription = settings.snapshot.lyricsSourceSwitchChanges.sink { rebuildCount += 1 }
    defer { subscription.cancel() }

    // What the page does when a row's switch is turned off, and back on.
    var list = LyricsSourceList(
        storedPriorityOrder: settings.lyricsSources.lyricsSourcePriorityOrder,
        disabledSourceIdentifiers: settings.lyricsSources.disabledLyricsSources
    )
    list.setEnabled(false, for: .kugou)
    settings.lyricsSources.disabledLyricsSources = list.disabledSourceIdentifiers
    #expect(rebuildCount == 1)

    list.setEnabled(true, for: .kugou)
    settings.lyricsSources.disabledLyricsSources = list.disabledSourceIdentifiers
    #expect(rebuildCount == 2)

    // Reordering, or choosing another ranking mode, leaves the sources as they are.
    list.moveSources(fromOffsets: IndexSet(integer: 0), toOffset: 3, in: .sourceFirst)
    settings.lyricsSources.lyricsSourcePriorityOrder = list.storedPriorityOrder
    settings.lyricsSources.lyricsSourceOrderingMode = LyricsSourceOrderingMode.sourceFirst.rawValue
    #expect(rebuildCount == 2)
}

/// The test above stops at the signal; `AppController` lives in the app
/// target, so this reads its source: each signal rebuilds the lyrics manager,
/// and the rebuild creates only the sources the switches leave on.
@Test
func appControllerRebuildsTheLyricsManagerOnEachSwitchChange() throws {
    let source = try ApplicationSource.text(of: "LyricsX/Component/AppController.swift")

    let rebuildOnSignal = #/settingsSnapshot\.lyricsSourceSwitchChanges\s*(?:\.receive\(on: DispatchQueue\.main\)\s*)?\.sink \{ \[weak self\] in\s*Task \{ @MainActor in await self\?\.updateLyricsManager\(\) \}\s*\}\s*\.store\(in: &cancelBag\)/#
    #expect(source.firstMatch(of: rebuildOnSignal) != nil, "AppController does not rebuild the lyrics manager on lyricsSourceSwitchChanges")

    let rebuild = try ApplicationSource.functionBody(named: "updateLyricsManager", in: source)
    let readsTheSwitches = #/let (\w+) = LyricsSourceSwitches\(disabledSourceIdentifiers: settingsSnapshot\.current\.lyricsSources\.disabledLyricsSources\)/#
    let switchesName = try #require(rebuild.firstMatch(of: readsTheSwitches)?.output.1, "updateLyricsManager does not read the switches")
    #expect(rebuild.contains(".filter { \(switchesName).isEnabled($0.id) }"), "the token-free sources are not filtered by the switches")
    #expect(rebuild.contains("if \(switchesName).isEnabled(.musixmatch)"), "Musixmatch is not filtered by the switches")
    #expect(rebuild.contains("\(switchesName).isEnabled(.appleMusic)"), "Apple Music is not filtered by the switches")
    #expect(rebuild.contains("lyricsManager = LyricsProviders.Group(providers: tokenFreeProviders"), "updateLyricsManager does not install the filtered sources")
}
