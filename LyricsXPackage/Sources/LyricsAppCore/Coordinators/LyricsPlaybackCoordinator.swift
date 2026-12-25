import AppKit
import Combine
import Dependencies
import Foundation
import LyricsFoundation
import LyricsSettings
import LyricsUtilities
import MusicPlayer
import OSToolbox

/// Composition root for live lyrics playback: coordinates player tracking,
/// provider refreshes, line synchronization, candidate searches, translation,
/// local library lookup, track offsets, Apple Music write-back, and desktop
/// widget snapshots.
@Loggable(subsystem: "com.JH.LyricsX.AppController", category: "AppController")
public final class LyricsPlaybackCoordinator: NSObject {
    public static let shared = LyricsPlaybackCoordinator()

    /// Box used during `init` so every collaborator can be stored as a non-optional
    /// `let` without capturing `self` before `super.init()` or forming a retain cycle.
    private final class WeakCoordinatorReference {
        weak var coordinator: LyricsPlaybackCoordinator?
    }

    @Dependency(\.settingsSnapshot) private var settingsSnapshot
    @Dependency(\.lyricsAppEnvironment) private var environment
    @Dependency(\.playbackRouteOffsets) private var playbackRouteOffsets
    @Dependency(\.artworkSimilarityScorer) private var artworkSimilarityScorer

    @Published public var currentLyrics: Lyrics? {
        willSet {
            currentLineIndex = nil
        }
        didSet {
            announceLyricsOffsetChange()
            scheduleCurrentLineCheck()
            performOnLyricsDisplayQueue {
                translation.startTranslation(for: currentLyrics)
            }
        }
    }

    @Published public var currentLineIndex: Int?

    public let providers: LyricsProviderCoordinator
    public let lineSynchronizer: LyricsLineSynchronizer
    public let musicWriter: MusicLyricsWriter
    public let library: LyricsLibraryRepository
    public let trackOffsets: TrackLyricsOffsetCoordinator
    public let search: LyricsSearchCoordinator
    public let translation: LyricsTranslationCoordinator
    public let widgetBridge: LyricsWidgetBridge

    private let rejections = LyricsSearchRejections()
    private var observations = Set<AnyCancellable>()
    private var hasStarted = false

    public var currentLyricsPublisher: AnyPublisher<Lyrics?, Never> {
        $currentLyrics.eraseToAnyPublisher()
    }

    public var currentLineIndexPublisher: AnyPublisher<Int?, Never> {
        $currentLineIndex.eraseToAnyPublisher()
    }

    public var candidateSwitchOutcomes: AnyPublisher<LyricsCandidateSwitchOutcome, Never> {
        search.switchOutcomes
    }

    @objc public dynamic var lyricsOffset: Int {
        get {
            currentLyrics?.offset ?? 0
        }
        set {
            performOnLyricsDisplayQueue {
                showLyricsEditedElsewhere()
                guard let currentLyrics else { return }
                currentLyrics.offset = newValue
                currentLyrics.metadata.needsPersist = true
                trackOffsets.recordAdjustment(newValue, on: currentLyrics, trackIdentifier: selectedPlayer.currentTrack?.id)
            }
            scheduleCurrentLineCheck()
        }
    }

    /// Only puts the collaborators together; `start()` sets playback going.
    ///
    /// This runs as the live value of `\.lyricsPlayback`, which
    /// swift-dependencies computes while holding the lock every dependency
    /// read takes. Waiting here for `DispatchQueue.lyricsDisplay`, whose code
    /// reads settings through that lock, hangs the app at launch. So nothing
    /// here may subscribe to the player or run code on that queue.
    private override init() {
        let coordinatorReference = WeakCoordinatorReference()
        @Dependency(\.artworkSimilarityScorer) var initialArtworkScorer

        let providers = LyricsProviderCoordinator(
            activePlayerName: { selectedPlayer.name },
            onAppleMusicSourceJoined: {
                coordinatorReference.coordinator?.retryAutomaticSearchIfNeeded()
            }
        )
        let lineSynchronizer = LyricsLineSynchronizer()
        let musicWriter = MusicLyricsWriter()
        let library = LyricsLibraryRepository(
            scriptingQueue: musicWriter.scriptingQueue,
            musicIsPlaying: { [musicWriter] track in
                musicWriter.musicIsPlaying(track)
            }
        )
        let trackOffsets = TrackLyricsOffsetCoordinator(musicWriter: musicWriter)
        let translation = LyricsTranslationCoordinator(
            currentTrack: { selectedPlayer.currentTrack },
            currentLyrics: { coordinatorReference.coordinator?.currentLyrics },
            applyTranslatedLyrics: { [trackOffsets] translatedLyrics in
                guard let coordinator = coordinatorReference.coordinator else { return }
                trackOffsets.noteTranslatedCopy(translatedLyrics, of: coordinator.currentLyrics)
                coordinator.currentLyrics = translatedLyrics
            }
        )
        let search = LyricsSearchCoordinator(
            artworkScorer: initialArtworkScorer,
            providerGroup: { [providers] in providers.lyricsManager },
            currentTrack: { selectedPlayer.currentTrack },
            currentPlayerBundleIdentifier: { selectedPlayer.currentPlayerBundleIdentifier },
            currentLyrics: { coordinatorReference.coordinator?.currentLyrics },
            setCurrentLyrics: { coordinatorReference.coordinator?.currentLyrics = $0 },
            onAutomaticSearchStarted: { [translation] request in
                performOnLyricsDisplayQueue {
                    translation.noteSearchStarted(identifier: request.id, isAutomatic: true)
                }
            },
            onAutomaticSearchFirstResultShown: { [translation] request, closingDate in
                MainActor.assumeIsolated {
                    translation.noteAutomaticSearchShowedFirstResult(
                        identifier: request.id,
                        closingAt: closingDate
                    )
                }
            },
            onAutomaticSearchEnded: { [translation] request in
                MainActor.assumeIsolated {
                    translation.noteAutomaticSearchEnded(identifier: request.id)
                }
            },
            onReplenishSearchStarted: { [translation] request in
                performOnLyricsDisplayQueue {
                    translation.noteSearchStarted(identifier: request.id, isAutomatic: false)
                }
            },
            onAutomaticSearchFinished: { track, title, artist in
                guard let coordinator = coordinatorReference.coordinator else { return }
                coordinator.loadLibraryLyricsIfSearchFoundNothing(for: track, title: title, artist: artist)
                if coordinator.settingsSnapshot.current.lab.writeToiTunesAutomatically {
                    coordinator.writeLyricsToMusic(for: track, automatically: true)
                }
            },
            onAutomaticSearchFailed: { track, title, artist in
                coordinatorReference.coordinator?.loadLibraryLyricsIfSearchFoundNothing(
                    for: track,
                    title: title,
                    artist: artist
                )
            },
            onRememberSelection: { [library] pick, track in
                library.rememberSelection(pick, for: track)
            },
            onWriteLyricsAutomatically: { track in
                coordinatorReference.coordinator?.writeLyricsToMusic(for: track, automatically: true)
            }
        )
        let widgetBridge = LyricsWidgetBridge(
            currentLyrics: { coordinatorReference.coordinator?.currentLyrics }
        )

        self.providers = providers
        self.lineSynchronizer = lineSynchronizer
        self.musicWriter = musicWriter
        self.library = library
        self.trackOffsets = trackOffsets
        self.search = search
        self.translation = translation
        self.widgetBridge = widgetBridge

        super.init()
        coordinatorReference.coordinator = self
    }

    /// Follows the player, the settings and the current track from here on.
    /// Call once at launch on the main thread, after the settings are loaded
    /// and `\.lyricsPlayback` has been resolved; later calls do nothing.
    public func start() {
        guard !hasStarted else { return }
        hasStarted = true

        MainActor.assumeIsolated {
            _ = providers.installTokenFreeProviders()
        }

        selectedPlayer.playbackStateWillChange
            .receive(on: DispatchQueue.lyricsDisplay)
            .invoke(LyricsPlaybackCoordinator.playbackStateChanged, weaklyOn: self)
            .store(in: &observations)

        // `lyrics.adjustedTimeDelay` reads `globalLyricsOffset` and the
        // current playback route's offset dynamically, so a change to either
        // must reschedule `currentLineIndex`.
        settingsSnapshot.changes(of: \.general.globalLyricsOffset)
            .merge(with: playbackRouteOffsets.currentRouteOffsetDidChange)
            .receive(on: DispatchQueue.lyricsDisplay)
            .sink { [weak self] in
                self?.scheduleCurrentLineCheck()
            }
            .store(in: &observations)

        providers.startObserving(
            playerTrackChanges: selectedPlayer.currentTrackWillChange.signal().eraseToAnyPublisher()
        )

        workspaceNC.publisher(for: NSWorkspace.didTerminateApplicationNotification, object: nil)
            .sink { [weak self] notification in
                guard let self,
                      let application = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else {
                    return
                }
                let bundleIdentifier = application.bundleIdentifier
                if self.settingsSnapshot.current.general.launchAndQuitWithPlayer,
                   (selectedPlayer.designatedPlayer as? MusicPlayers.Scriptable)?.playerBundleID == bundleIdentifier {
                    self.environment.terminateApplication()
                }
            }
            .store(in: &observations)

        widgetBridge.startObserving(
            currentLyricsPublisher: currentLyricsPublisher,
            currentLineIndexPublisher: currentLineIndexPublisher
        )

        translation.startObservingSettings()

        // Last, once everything that follows a track is in place: the
        // publisher starts with the track playing now, so this handles the song
        // playing at launch too, on the queue where its embedded lyrics may be
        // read.
        //
        // Dedup by track id (MusicTrack.Equatable compares ids) so that
        // SystemMedia's artwork-only updates within the same song do not
        // re-trigger lyrics search.
        selectedPlayer.currentTrackWillChange
            .removeDuplicates()
            .signal()
            .receive(on: DispatchQueue.lyricsDisplay)
            .invoke(LyricsPlaybackCoordinator.currentTrackChanged, weaklyOn: self)
            .store(in: &observations)

        Task { await providers.reloadProviders() }
    }

    // MARK: - KVO Offset Notification

    /// Announces `lyricsOffset` changes on the main thread so Cocoa bindings
    /// (such as the status menu's offset field) update safely even when
    /// `currentLyrics` is replaced on `DispatchQueue.lyricsDisplay`.
    private func announceLyricsOffsetChange() {
        let announce = { [self] in
            willChangeValue(forKey: "lyricsOffset")
            didChangeValue(forKey: "lyricsOffset")
        }
        if Thread.isMainThread {
            announce()
        } else {
            DispatchQueue.main.async(execute: announce)
        }
    }

    // MARK: - Track & Playback Lifecycle

    public func currentTrackChanged() {
        // Ahead of clearing the lyrics below, so the widget knows to wait for
        // the new track's.
        widgetBridge.noteTrackChanged()
        performOnLyricsDisplayQueue {
            translation.resetForTrackChange()
            if currentLyrics?.metadata.needsPersist == true {
                currentLyrics?.persist()
            }
            trackOffsets.finishTrack(displaying: currentLyrics)
        }
        currentLyrics = nil
        currentLineIndex = nil

        guard let track = selectedPlayer.currentTrack else {
            search.resetForTrackChange(newTrackIdentifier: nil)
            Task { await artworkSimilarityScorer.updateNowPlaying(image: nil, trackId: nil) }
            return
        }

        search.resetForTrackChange(newTrackIdentifier: track.id)
        let nowPlayingImage = track.artwork
        let nowPlayingTrackIdentifier = track.id
        Task { await artworkSimilarityScorer.updateNowPlaying(image: nowPlayingImage, trackId: nowPlayingTrackIdentifier) }

        let title = track.title ?? ""
        let artist = track.artist ?? ""

        guard !rejections.containsTrack(track) else {
            return
        }

        if let selectedLyrics = library.loadUserSelectedLyrics(for: track, title: title, artist: artist) {
            display(selectedLyrics, for: track)
            search.adoptAsSoleCandidate(selectedLyrics.lyrics)
            return
        }

        if let lookupResult = library.automaticLocalLookup(for: track, title: title, artist: artist) {
            display(lookupResult.loaded, for: track)
            search.adoptAsSoleCandidate(lookupResult.loaded.lyrics)
            if lookupResult.endsLookup {
                return
            }
        }

        if rejections.containsAlbum(of: track) {
            return
        }

        search.startAutomaticSearch(for: track, title: title, artist: artist)
    }

    private func retryAutomaticSearchIfNeeded() {
        guard let trackIdentifier = selectedPlayer.currentTrack?.id else { return }
        DispatchQueue.lyricsDisplay.async { [weak self] in
            guard let self,
                  selectedPlayer.currentTrack?.id == trackIdentifier,
                  self.search.shouldRetryAutomaticSearch(forTrackIdentifier: trackIdentifier) else {
                return
            }
            self.currentTrackChanged()
        }
    }

    private func loadLibraryLyricsIfSearchFoundNothing(
        for track: MusicTrack,
        title: String,
        artist: String
    ) {
        guard currentLyrics == nil,
              selectedPlayer.currentTrack?.id == track.id,
              let fallbackLyrics = library.loadLibraryFallbackLyrics(title: title, artist: artist) else {
            return
        }
        display(fallbackLyrics, for: track)
        search.adoptAsSoleCandidate(fallbackLyrics.lyrics)
    }

    /// Shows what the user has made of the lyrics on screen in another app
    /// since they were read. An offset set now is then saved with the edited
    /// lyrics, where a save would otherwise keep the edit and drop the offset,
    /// and switching candidates back and forth comes back to the edit.
    private func showLyricsEditedElsewhere() {
        guard let track = selectedPlayer.currentTrack,
              let lyrics = lyricsOnScreen(for: track),
              let editedLyrics = library.lyricsEditedElsewhere(since: lyrics) else {
            return
        }
        search.replaceCandidateOnScreen(with: editedLyrics.lyrics)
        display(editedLyrics, for: track)
    }

    /// Puts local lyrics on screen with the offset remembered for them.
    private func display(_ loaded: LoadedLocalLyrics, for track: MusicTrack) {
        performOnLyricsDisplayQueue {
            trackOffsets.display(loaded, for: track)
            currentLyrics = loaded.lyrics
        }
    }

    private func playbackStateChanged(_ playbackState: PlaybackState) {
        lineSynchronizer.handlePlaybackStateChange(
            playbackState,
            currentLyrics: currentLyrics,
            currentLineIndex: currentLineIndex,
            hasCurrentTrack: selectedPlayer.currentTrack != nil,
            trackDuration: selectedPlayer.currentTrack?.duration,
            onLineIndexChanged: { [weak self] index in
                self?.currentLineIndex = index
            },
            reschedule: { [weak self] in
                self?.scheduleCurrentLineCheck()
            }
        )
    }

    public func scheduleCurrentLineCheck(playbackState: PlaybackState? = nil) {
        let resolvedPlaybackState = playbackState ?? MusicPlayers.Selected.shared.playbackState
        lineSynchronizer.scheduleCurrentLineCheck(
            playbackState: resolvedPlaybackState,
            currentLyrics: currentLyrics,
            currentLineIndex: currentLineIndex,
            trackDuration: selectedPlayer.currentTrack?.duration,
            onLineIndexChanged: { [weak self] index in
                self?.currentLineIndex = index
            },
            reschedule: { [weak self] in
                self?.scheduleCurrentLineCheck()
            }
        )
    }

    // MARK: - Candidate Switching & Search Panel Adoption

    public func advanceToNextLyricsCandidate() {
        performOnLyricsDisplayQueue {
            showLyricsEditedElsewhere()
            // Lyrics just typed for a song without any are not on screen yet.
            // The next candidate is saved over them, so they have to be among
            // the candidates to be gone back to.
            if let track = selectedPlayer.currentTrack, let typedLyrics = library.lyricsWrittenByTheUser(for: track) {
                search.insertIntoCandidatePool(typedLyrics, for: track)
            }
        }
        search.advanceToNextCandidate()
    }

    public func adoptLyricsCandidates(
        _ candidates: [Lyrics],
        selecting selectedCandidate: Lyrics,
        for track: MusicTrack
    ) {
        search.adoptCandidates(candidates, selecting: selectedCandidate, for: track)
    }

    public func cancelLyricsSearches() {
        search.cancelSearches()
    }

    // MARK: - Local Library & Import

    public func localLyricsChoices(for track: MusicTrack) -> [LocalLyricsChoice] {
        library.localLyricsChoices(for: track)
    }

    public func applyLocalLyrics(_ choice: LocalLyricsChoice, for track: MusicTrack) {
        guard selectedPlayer.currentTrack?.id == track.id else {
            return
        }
        cancelLyricsSearches()
        rejections.liftTrack(track)
        rejections.liftAlbum(of: track)
        let lyrics = choice.loaded.lyrics
        display(choice.loaded, for: track)
        let otherCandidates = search.candidatePoolTrackIdentifier == track.id
            ? LyricsSearchCoordinator.candidates(search.candidatePool.candidates, otherThan: lyrics)
            : []
        adoptLyricsCandidates(otherCandidates + [lyrics], selecting: lyrics, for: track)
        rememberLyricsSelection(choice.source, for: track)
    }

    public func rememberLyricsSelection(_ pick: LocalLyricsSource, for track: MusicTrack) {
        library.rememberSelection(pick, for: track)
    }

    public func importLyrics(_ lyricsString: String, filePath: String? = nil) throws {
        let (lyrics, track) = try library.prepareImportedLyrics(
            lyricsString,
            filePath: filePath,
            for: selectedPlayer.currentTrack
        )
        let didPersist = performOnLyricsDisplayQueue {
            currentLyrics = lyrics
            return lyrics.persist(asHandPick: true)
        }
        adoptLyricsCandidates([lyrics], selecting: lyrics, for: track)
        rejections.liftTrack(track)
        rejections.liftAlbum(of: track)
        if didPersist, let persistedURL = lyrics.metadata.localURL {
            rememberLyricsSelection(.file(persistedURL), for: track)
        }
    }

    // MARK: - Apple Music Write-back

    public func writeLyricsToMusic(for track: MusicTrack, automatically: Bool) {
        guard let lyrics = lyricsOnScreen(for: track) else { return }
        musicWriter.writeLyrics(lyrics, for: track, automatically: automatically)
    }

    /// The lyrics on screen, if they are `track`'s. Right after a song change
    /// they still belong to the song before, until the queue has handled it.
    func lyricsOnScreen(for track: MusicTrack) -> Lyrics? {
        performOnLyricsDisplayQueue {
            search.candidatePoolTrackIdentifier == track.id ? currentLyrics : nil
        }
    }

    public func removeRejectedLyricsFromMusic(of track: MusicTrack) {
        musicWriter.removeRejectedLyrics(of: track)
    }

    // MARK: - Translation

    public func retryLyricsTranslation() {
        translation.retryTranslation()
    }

    // MARK: - Desktop Widget Bridge

    public func updateWidgetSnapshot() {
        widgetBridge.updateSnapshot()
    }

    public func retireWidgetSnapshot() {
        widgetBridge.retireSnapshot()
    }

    public func togglePlaybackFromWidget() async {
        await widgetBridge.togglePlayback()
    }

    public func skipToNextTrackFromWidget() async {
        await widgetBridge.skipToNextTrack()
    }

    public func skipToPreviousTrackFromWidget() async {
        await widgetBridge.skipToPreviousTrack()
    }
}
