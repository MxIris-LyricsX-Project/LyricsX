import Combine
import Foundation
import LyricsFoundation
import Testing
import UIFoundationSettings
@testable import LyricsSettings

// A lyrics source switched off is never created for the search, so switching
// one on or off has to rebuild the app's lyrics manager.
// `LyricsProviderCoordinator` rebuilds it on each signal of
// `lyricsSourceSwitchChanges`; the Lyrics Sources page only writes the switches.
// Reordering sends nothing: ranking reads the order each time it compares two
// candidates.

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

/// The test above stops at the signal; this locks `LyricsProviderCoordinator`
/// and `LyricsPlaybackCoordinator`: the playback coordinator starts provider
/// observation, each signal reloads the providers, and the reload creates only
/// the sources the switches leave on.
@Test
func providerCoordinatorRebuildsTheLyricsManagerOnEachSwitchChange() throws {
    let playbackSource = try ApplicationSource.text(of: "LyricsXPackage/Sources/LyricsAppCore/Coordinators/LyricsPlaybackCoordinator.swift")
    #expect(playbackSource.contains("providers.startObserving("), "LyricsPlaybackCoordinator does not start observing provider settings")

    let source = try ApplicationSource.text(of: "LyricsXPackage/Sources/LyricsAppCore/Coordinators/LyricsProviderCoordinator.swift")

    let rebuildOnSignal = #/settingsSnapshot\.lyricsSourceSwitchChanges\s*(?:\.receive\(on: DispatchQueue\.main\)\s*)?\.sink \{ \[weak self\] in\s*Task \{ @MainActor in await self\?\.reloadProviders\(\) \}\s*\}\s*\.store\(in: &observations\)/#
    #expect(source.firstMatch(of: rebuildOnSignal) != nil, "LyricsProviderCoordinator does not rebuild the lyrics manager on lyricsSourceSwitchChanges")

    let readsTheSwitches = #/let (\w+) = LyricsSourceSwitches\(\s*disabledSourceIdentifiers: settingsSnapshot\.current\.lyricsSources\.disabledLyricsSources\s*\)/#

    // The sources that need no token, installed at launch too.
    let installation = try ApplicationSource.functionBody(named: "installTokenFreeProviders", in: source)
    let installationSwitchesName = try #require(installation.firstMatch(of: readsTheSwitches)?.output.1, "installTokenFreeProviders does not read the switches")
    #expect(installation.contains("enabledTokenFreeServiceIdentifiers(using: \(installationSwitchesName))"), "installTokenFreeProviders does not filter its sources through enabledTokenFreeServiceIdentifiers")
    #expect(installation.contains("lyricsManager = LyricsProviders.Group(providers: tokenFreeProviders"), "installTokenFreeProviders does not install the filtered sources")

    let rebuild = try ApplicationSource.functionBody(named: "reloadProviders", in: source)
    #expect(rebuild.contains("= installTokenFreeProviders()"), "reloadProviders does not install the filtered sources")
    let rebuildSwitchesName = try #require(rebuild.firstMatch(of: readsTheSwitches)?.output.1, "reloadProviders does not read the switches")
    #expect(rebuild.contains("\(rebuildSwitchesName).isEnabled(.appleMusic)"), "Apple Music is not filtered by the switches")

    let filterHelper = try ApplicationSource.functionBody(named: "enabledTokenFreeServiceIdentifiers", in: source)
    #expect(filterHelper.contains(".filter { sourceSwitches.isEnabled($0) }"), "the token-free sources are not filtered by the switches")
    #expect(filterHelper.contains("if sourceSwitches.isEnabled(.musixmatch)"), "Musixmatch is not filtered by the switches")
}
