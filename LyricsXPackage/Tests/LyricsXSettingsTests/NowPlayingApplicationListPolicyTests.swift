import Foundation
import Testing
import UIFoundationSettings
@testable import LyricsXSettings

// The Lab page's list of apps the system-wide now playing player follows.
// The SwiftUI sheet stores the list after every add and remove, and
// `SelectedPlayer` follows it through the snapshot; the old sheet stored it
// only when "Close" was clicked, so the player kept the old list while the
// sheet was open, and closing it any other way lost the edits.

private let music = "com.apple.Music"
private let qqMusicEmbeddedPlayer = "com.tencent.QQMusic.D5Q73692VW"
private let netEaseCloudMusic = "com.netease.163music"

@MainActor
private func makeSettings() -> SettingsAccess {
    SettingsAccess(store: SettingsStore(defaultValue: Settings(), storage: InMemorySettingsStorage(), autoSaveDelay: .seconds(60)))
}

/// What the sheet does with the list after adding apps.
@MainActor
private func add(_ bundleIdentifiers: [String], to settings: SettingsAccess) {
    if let list = NowPlayingApplicationListPolicy.list(adding: bundleIdentifiers, to: settings.lab.systemWideNowPlayingAppList) {
        settings.lab.systemWideNowPlayingAppList = list
    }
}

/// What the sheet does with the list after removing the selected apps.
@MainActor
private func remove(_ bundleIdentifiers: Set<String>, from settings: SettingsAccess) {
    if let list = NowPlayingApplicationListPolicy.list(removing: bundleIdentifiers, from: settings.lab.systemWideNowPlayingAppList) {
        settings.lab.systemWideNowPlayingAppList = list
    }
}

@Test @MainActor
func nowPlayingAppListSavesOnEachChange() {
    let settings = makeSettings()
    settings.lab.systemWideNowPlayingAppList = [music]
    var publishedLists: [[String]] = []
    let cancellable = settings.snapshot.publisher(for: \.lab.systemWideNowPlayingAppList)
        .sink { publishedLists.append($0) }

    // Apps chosen in the open panel.
    add([netEaseCloudMusic], to: settings)
    #expect(settings.snapshot.current.lab.systemWideNowPlayingAppList == [music, netEaseCloudMusic])

    // "Add Current Playing": the identifier MediaRemote reports.
    add([qqMusicEmbeddedPlayer], to: settings)
    #expect(settings.snapshot.current.lab.systemWideNowPlayingAppList == [music, netEaseCloudMusic, qqMusicEmbeddedPlayer])

    // An app already listed changes nothing and stores nothing.
    add([music], to: settings)

    // − removes the selected rows.
    remove([music, qqMusicEmbeddedPlayer], from: settings)
    #expect(settings.snapshot.current.lab.systemWideNowPlayingAppList == [netEaseCloudMusic])

    // SelectedPlayer subscribes to the snapshot: it saw each change as it
    // was stored, with no "Close" in between.
    #expect(publishedLists == [
        [music],
        [music, netEaseCloudMusic],
        [music, netEaseCloudMusic, qqMusicEmbeddedPlayer],
        [netEaseCloudMusic],
    ])
    cancellable.cancel()
}

@Test
func aListWrittenWithRepeatsShowsAndStoresEachAppOnce() {
    let storedList = [music, netEaseCloudMusic, music]

    #expect(NowPlayingApplicationListPolicy.applications(in: storedList) == [music, netEaseCloudMusic])
    // The first change stores the list without the repeat, as the old sheet
    // did when it was closed.
    #expect(NowPlayingApplicationListPolicy.list(adding: [qqMusicEmbeddedPlayer, qqMusicEmbeddedPlayer], to: storedList)
        == [music, netEaseCloudMusic, qqMusicEmbeddedPlayer])
    #expect(NowPlayingApplicationListPolicy.list(removing: [netEaseCloudMusic], from: storedList) == [music])
}

@Test
func changesThatLeaveTheListAsStoredStoreNothing() {
    let storedList = [music, netEaseCloudMusic]

    #expect(NowPlayingApplicationListPolicy.list(adding: [music], to: storedList) == nil)
    #expect(NowPlayingApplicationListPolicy.list(adding: [], to: storedList) == nil)
    #expect(NowPlayingApplicationListPolicy.list(removing: [qqMusicEmbeddedPlayer], from: storedList) == nil)
}
