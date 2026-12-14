import Combine
import Foundation
import Testing
import UIFoundationSettings
@testable import LyricsXSettings

@MainActor
private func makeSettings(storage: InMemorySettingsStorage = InMemorySettingsStorage()) -> SettingsAccess {
    SettingsAccess(store: SettingsStore(defaultValue: Settings(), storage: storage, autoSaveDelay: .seconds(60)))
}

/// `UserDefaults` let a background reader see a write as soon as it returned;
/// the snapshot has to as well.
@Test @MainActor
func snapshotHasTheNewValueWhenTheWriteReturns() {
    let settings = makeSettings()

    settings.desktopLyrics.desktopLyricsEnabled = false
    #expect(settings.snapshot.current.desktopLyrics.desktopLyricsEnabled == false)

    settings.lyricsSources.lyricsPriorityWindow = 12
    #expect(settings.snapshot.current.lyricsSources.lyricsPriorityWindow == 12)

    // A write through a key path, as a binding proxy does.
    settings.current[keyPath: \Settings.translation.aiLyricsTranslationModel] = "model"
    #expect(settings.snapshot.current.translation.aiLyricsTranslationModel == "model")
}

@Test @MainActor
func snapshotIsReadableFromABackgroundQueue() async {
    let settings = makeSettings()
    settings.general.globalLyricsOffset = 320
    let reader = settings.snapshot

    let offsetSeenInTheBackground = await withCheckedContinuation { continuation in
        DispatchQueue.global(qos: .userInitiated).async {
            continuation.resume(returning: reader.current.general.globalLyricsOffset)
        }
    }

    #expect(offsetSeenInTheBackground == 320)
}

/// Decoding assigns every branch, which runs every `didSet`; only the model
/// the store adopted may move the snapshot.
@Test @MainActor
func decodingAModelLeavesTheLiveSnapshotAlone() throws {
    let settings = makeSettings()
    settings.general.globalLyricsOffset = 100

    let other = Settings()
    other.general.globalLyricsOffset = 900
    other.menuBar.menuBarLyricsEnabled = true
    let decoded = try JSONDecoder().decode(Settings.self, from: JSONEncoder().encode(other))
    decoded.general.globalLyricsOffset = 901

    #expect(settings.snapshot.current.general.globalLyricsOffset == 100)
    #expect(settings.snapshot.current.menuBar.menuBarLyricsEnabled == false)
}

/// `load()` swaps in a decoded model: the snapshot has to follow it, take
/// every branch from it at once, and stop following the model it replaced.
@Test @MainActor
func loadReattachesTheRelayAndRefreshesTheWholeSnapshot() throws {
    let stored = Settings()
    stored.general.globalLyricsOffset = -150
    stored.desktopLyrics.desktopLyricsFontName = "Avenir"
    stored.lab.useSystemWideNowPlaying = true
    let storage = InMemorySettingsStorage(storedData: try JSONEncoder().encode(stored))
    let settings = makeSettings(storage: storage)
    let modelBeforeLoad = settings.current

    let legacyDomainName = "LyricsXSettingsTests.Snapshot.\(UUID().uuidString)"
    let legacyDefaults = try #require(UserDefaults(suiteName: legacyDomainName))
    // Nothing is stored in this domain, so neither it nor a file for it is
    // ever created: the stored settings load without consulting it.

    let outcome = settings.load(legacyDefaults: legacyDefaults, legacyDomainName: legacyDomainName)

    #expect(outcome == .loaded)
    #expect(settings.snapshot.current == SettingsSnapshot(stored))

    settings.menuBar.menuBarLyricsEnabled = true
    #expect(settings.snapshot.current.menuBar.menuBarLyricsEnabled == true)

    modelBeforeLoad.general.globalLyricsOffset = 7
    #expect(settings.snapshot.current.general.globalLyricsOffset == -150)
}

@Test @MainActor
func publisherSendsTheCurrentValueThenEachDistinctChange() {
    let settings = makeSettings()
    settings.general.globalLyricsOffset = 50
    var receivedOffsets: [Int] = []

    let cancellable = settings.snapshot.publisher(for: \.general.globalLyricsOffset)
        .sink { receivedOffsets.append($0) }
    settings.general.globalLyricsOffset = 100
    settings.general.globalLyricsOffset = 100
    settings.general.strictSearchEnabled = true
    settings.desktopLyrics.desktopLyricsFontSize = 30
    settings.general.globalLyricsOffset = 200

    #expect(receivedOffsets == [50, 100, 200])
    cancellable.cancel()
}

/// What a subscription to several preferences gets: nothing on
/// subscribing, then one signal for each write that changes any of them, on
/// the thread that wrote it, and none for a write that changes nothing it
/// watches — what GenericID's publisher for a list of keys sent.
@Test @MainActor
func changesSendNothingAtFirstThenOnceForEachWriteThatChangesAWatchedValue() {
    let settings = makeSettings()
    var signalsOnTheMainThread: [Bool] = []

    let cancellable = settings.snapshot
        .changes(of: \.general.globalLyricsOffset, \.desktopLyrics.desktopLyricsFontSize)
        .sink { signalsOnTheMainThread.append(Thread.isMainThread) }
    #expect(signalsOnTheMainThread.isEmpty)

    settings.general.globalLyricsOffset = 100
    settings.general.globalLyricsOffset = 100
    settings.general.strictSearchEnabled = true
    settings.desktopLyrics.desktopLyricsFontSize = 30
    settings.desktopLyrics.desktopLyricsFontName = "Menlo"

    #expect(signalsOnTheMainThread == [true, true])
    cancellable.cancel()
}

/// A subscriber reading the snapshot from its handler sees the value it was
/// sent, not the one before.
@Test @MainActor
func aSubscriberReadingTheSnapshotSeesTheValueItWasSent() {
    let settings = makeSettings()
    let reader = settings.snapshot
    var snapshotOffsetsSeenInHandler: [Int] = []

    let cancellable = reader.publisher(for: \.general.globalLyricsOffset)
        .dropFirst()
        .sink { _ in snapshotOffsetsSeenInHandler.append(reader.current.general.globalLyricsOffset) }
    settings.general.globalLyricsOffset = 400

    #expect(snapshotOffsetsSeenInHandler == [400])
    cancellable.cancel()
}

@Test @MainActor
func replacingTheModelMovesTheSnapshotToTheReplacement() {
    let settings = makeSettings()
    let replaced = settings.current
    let replacement = Settings()
    replacement.filter.lyricsFilterEnabled = false

    settings.current = replacement

    #expect(settings.snapshot.current.filter.lyricsFilterEnabled == false)
    replaced.filter.lyricsFilterEnabled = true
    #expect(settings.snapshot.current.filter.lyricsFilterEnabled == false)
}
