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
