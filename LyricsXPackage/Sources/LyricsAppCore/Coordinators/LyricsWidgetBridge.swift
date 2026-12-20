import Combine
import Foundation
import LyricsFoundation
import LyricsSettings
import LyricsUtilities
import LyricsWidgetShared
import MusicPlayer

/// Bridges live playback, lyrics, and display preferences into the App Group
/// widget snapshot and answers playback AppIntents triggered from desktop widgets.
public final class LyricsWidgetBridge {
    @Dependency(\.settingsSnapshot) private var settingsSnapshot

    private static let widgetTrackChangeTimeout: TimeInterval = 4

    private let widgetDataStore: WidgetDataStore
    private let player: () -> MusicPlayers.Selected
    private let currentLyrics: () -> Lyrics?

    /// The widget's cover for the playing track, read and written on
    /// `DispatchQueue.lyricsDisplay`.
    private var widgetCoverArtworkCache = WidgetCoverArtworkCache()

    /// Set once the app quits and clears the widget's snapshot so nothing
    /// writes it back. Read and written on `DispatchQueue.lyricsDisplay`.
    private var widgetSnapshotIsRetired = false

    private lazy var reloadCoordinator = WidgetReloadCoordinator { [unowned self] playbackState in
        self.writeSnapshot(playbackState: playbackState)
    }

    private var observations = Set<AnyCancellable>()

    public init(
        groupIdentifier: String? = nil,
        player: @escaping () -> MusicPlayers.Selected = { selectedPlayer },
        currentLyrics: @escaping () -> Lyrics?
    ) {
        @Dependency(\.lyricsAppConfiguration) var configuration
        self.widgetDataStore = WidgetDataStore(groupIdentifier: groupIdentifier ?? configuration.groupIdentifier)
        self.player = player
        self.currentLyrics = currentLyrics
    }

    /// Subscribes to lyrics, line index, playback state, and display settings
    /// changes to keep the desktop widget timeline in sync.
    public func startObserving(
        currentLyricsPublisher: AnyPublisher<Lyrics?, Never>,
        currentLineIndexPublisher: AnyPublisher<Int?, Never>
    ) {
        currentLyricsPublisher
            .map { $0 != nil }
            .sink { [weak self] hasLyrics in
                self?.reloadCoordinator.note(.lyricsChanged(hasLyrics: hasLyrics))
            }
            .store(in: &observations)

        player().playbackStateWillChange
            .sink { [weak self] playbackState in
                guard let self else { return }
                self.reloadCoordinator.notePlaybackState(
                    isPlaying: playbackState.isPlaying,
                    position: playbackState.time,
                    trackDuration: self.player().currentTrack?.duration
                )
            }
            .store(in: &observations)

        settingsSnapshot.changes(of: \.general.preferBilingualLyrics, \.translation.preferredLyricsTranslationLanguage)
            .sink { [weak self] in
                self?.reloadCoordinator.note(.displaySettingsChanged)
            }
            .store(in: &observations)

        currentLineIndexPublisher
            .signal()
            .receive(on: DispatchQueue.lyricsDisplay)
            .sink { [weak self] in
                self?.updateSnapshot()
            }
            .store(in: &observations)
    }

    /// Notifies the widget reload scheduler that the active track changed.
    public func noteTrackChanged() {
        reloadCoordinator.note(.trackChanged)
    }

    /// The widget's play/pause button. Returns only once the snapshot reflects
    /// the toggled state.
    public func togglePlayback() async {
        let activePlayer = player()
        let playbackStateBeforeToggle = await MainActor.run {
            let playbackState = activePlayer.playbackState
            activePlayer.playPause()
            return playbackState
        }
        let expectedPlaybackState: PlaybackState = playbackStateBeforeToggle.isPlaying
            ? .paused(time: playbackStateBeforeToggle.time)
            : .playing(start: Date().addingTimeInterval(-playbackStateBeforeToggle.time))
        await reloadCoordinator.deliverPlaybackToggle(expectedPlaybackState: expectedPlaybackState)
    }

    /// The widget's next-track button.
    public func skipToNextTrack() async {
        let activePlayer = player()
        await MainActor.run {
            activePlayer.skipToNextItem()
        }
        await reloadCoordinator.waitForTrackChangeDelivery(timeout: Self.widgetTrackChangeTimeout)
    }

    /// The widget's previous-track button.
    public func skipToPreviousTrack() async {
        let activePlayer = player()
        await MainActor.run {
            activePlayer.skipToPreviousItem()
        }
        await reloadCoordinator.waitForTrackChangeDelivery(timeout: Self.widgetTrackChangeTimeout)
    }

    /// Refreshes the persisted snapshot on lyric-line transitions without
    /// rebuilding the WidgetKit timeline. Must run on `DispatchQueue.lyricsDisplay`.
    public func updateSnapshot() {
        guard #available(macOS 14, *) else { return }
        writeSnapshot(playbackState: nil)
    }

    /// Clears the widget snapshot as the app quits and triggers an immediate
    /// reload. Must run on `DispatchQueue.lyricsDisplay`.
    public func retireSnapshot() {
        widgetSnapshotIsRetired = true
        widgetDataStore.clear()
        reloadCoordinator.deliverClearedSnapshotNow()
    }

    @discardableResult
    public func writeSnapshot(playbackState explicitPlaybackState: PlaybackState?) -> LyricsWidgetData? {
        guard !widgetSnapshotIsRetired else { return nil }
        let activePlayer = player()
        guard let track = activePlayer.currentTrack else {
            widgetDataStore.clear()
            return nil
        }

        let playbackState = explicitPlaybackState ?? activePlayer.playbackState
        let playbackTime = playbackState.time
        let activeLyrics = currentLyrics()

        var lyricsLines: [LyricsLineEntry] = []
        var widgetCurrentLineIndex = 0

        if let lyrics = activeLyrics {
            let enabledLines = lyrics.lines.enumerated().filter { $0.element.enabled }
            let contextRadius = 50
            let (currentIndex, _) = lyrics[playbackTime + lyrics.adjustedTimeDelay]

            let enabledCurrentPosition = enabledLines.firstIndex { $0.offset == currentIndex } ?? 0
            let startPosition = max(0, enabledCurrentPosition - contextRadius)
            let endPosition = min(enabledLines.count - 1, enabledCurrentPosition + contextRadius)

            if startPosition <= endPosition {
                let windowSlice = enabledLines[startPosition ... endPosition]
                let sliceArray = Array(windowSlice)
                lyricsLines = sliceArray.enumerated().map { windowIndex, indexedLine in
                    let line = indexedLine.element
                    let endTime: TimeInterval? = (windowIndex + 1 < sliceArray.count)
                        ? sliceArray[windowIndex + 1].element.position
                        : nil

                    return LyricsLineEntry(
                        text: line.content,
                        translation: lyrics.displayTranslation(for: line),
                        startTime: line.position,
                        endTime: endTime
                    )
                }
                widgetCurrentLineIndex = enabledCurrentPosition - startPosition
            }
        }

        var backgroundColor: CodableColor?
        if let artwork = track.resolvedArtwork {
            if let artworkImage = artwork.cgImage(forProposedRect: nil, context: nil, hints: nil),
               let cover = widgetCoverArtworkCache.artwork(for: artworkImage, trackIdentifier: track.id) {
                backgroundColor = cover.backgroundColor
                try? widgetDataStore.writeCover(cover.jpegData)
            }
        } else {
            widgetDataStore.clearCover()
        }

        let lyricsTimeDelay = activeLyrics?.adjustedTimeDelay ?? 0
        let widgetData = LyricsWidgetData(
            trackTitle: track.title ?? "Unknown",
            artist: track.artist ?? "Unknown",
            albumName: track.album,
            backgroundColor: backgroundColor,
            lyricsLines: lyricsLines,
            currentLineIndex: widgetCurrentLineIndex,
            isPlaying: playbackState.isPlaying,
            timestamp: Date(),
            playbackPosition: playbackTime + lyricsTimeDelay,
            showsTranslation: settingsSnapshot.current.general.preferBilingualLyrics
        )

        try? widgetDataStore.write(widgetData)
        return widgetData
    }
}
