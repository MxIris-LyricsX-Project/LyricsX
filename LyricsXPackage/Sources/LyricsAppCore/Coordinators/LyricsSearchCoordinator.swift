import Combine
import Foundation
import LyricsFoundation
import LyricsSettings
import LyricsUtilities
import MusicPlayer
import OSToolbox

/// What a "switch to the next lyrics candidate" request ended up doing.
public enum LyricsCandidateSwitchOutcome: Equatable, Sendable {
    /// Moved onto another candidate. `position` is 1-based, for display.
    case switched(position: Int, total: Int, service: String?)
    /// The pool held nothing to switch to, so a search is running now to fill it.
    case searching
    /// That search finished without turning up anything other than what is
    /// already on screen.
    case exhausted
    /// Nothing is playing.
    case unavailable
}

/// Manages online lyrics searches, candidate pool ranking/pinning, artwork
/// similarity boosts, and next-candidate switching.
@Loggable(subsystem: "com.JH.LyricsX.AppController", category: "LyricsSearchCoordinator")
public final class LyricsSearchCoordinator {
    @Dependency(\.settingsSnapshot) private var settingsSnapshot

    public private(set) var searchRequest: LyricsSearchRequest?
    public private(set) var searchTask: Task<Void, Never>?

    /// Every candidate the current track's search produced, ordered by the same
    /// relation the manual search panel sorts its list by.
    public private(set) var candidatePool = PriorityOrderedCandidatePool<Lyrics>(hasHigherPriority: lyricsHasHigherPriority)

    /// The track the pool was filled for.
    public private(set) var candidatePoolTrackIdentifier: String?

    /// The track the automatic search last started for. Confined to
    /// `DispatchQueue.lyricsDisplay`.
    public private(set) var automaticSearchTrackIdentifier: String?

    /// Set once the user picks a candidate by hand so late arrivals never
    /// yank the screen off the user's pick.
    public private(set) var selectionIsPinned = false

    private var candidateReplenishTask: Task<Void, Never>?

    public let switchOutcomesSubject = PassthroughSubject<LyricsCandidateSwitchOutcome, Never>()
    public var switchOutcomes: AnyPublisher<LyricsCandidateSwitchOutcome, Never> {
        switchOutcomesSubject.eraseToAnyPublisher()
    }

    private let userDefaults: UserDefaults
    let artworkScorer: ArtworkSimilarityScorer
    private let providerGroup: () -> LyricsProvider
    private let currentTrack: () -> MusicTrack?
    private let currentPlayerBundleIdentifier: () -> String?
    private let currentLyrics: () -> Lyrics?
    private let setCurrentLyrics: (Lyrics?) -> Void
    private let onAutomaticSearchStarted: (LyricsSearchRequest) -> Void
    private let onAutomaticSearchFirstResultShown: (LyricsSearchRequest, Date) -> Void
    private let onAutomaticSearchEnded: (LyricsSearchRequest) -> Void
    private let onReplenishSearchStarted: (LyricsSearchRequest) -> Void
    private let onAutomaticSearchFinished: (MusicTrack, String, String) -> Void
    private let onAutomaticSearchFailed: (MusicTrack, String, String) -> Void
    private let onRememberSelection: (LocalLyricsSource, MusicTrack) -> Void
    private let onWriteLyricsAutomatically: (MusicTrack) -> Void

    public init(
        userDefaults: UserDefaults = defaults,
        artworkScorer: ArtworkSimilarityScorer? = nil,
        providerGroup: @escaping () -> LyricsProvider,
        currentTrack: @escaping () -> MusicTrack?,
        currentPlayerBundleIdentifier: @escaping () -> String?,
        currentLyrics: @escaping () -> Lyrics?,
        setCurrentLyrics: @escaping (Lyrics?) -> Void,
        onAutomaticSearchStarted: @escaping (LyricsSearchRequest) -> Void = { _ in },
        onAutomaticSearchFirstResultShown: @escaping (LyricsSearchRequest, Date) -> Void = { _, _ in },
        onAutomaticSearchEnded: @escaping (LyricsSearchRequest) -> Void = { _ in },
        onReplenishSearchStarted: @escaping (LyricsSearchRequest) -> Void = { _ in },
        onAutomaticSearchFinished: @escaping (MusicTrack, String, String) -> Void = { _, _, _ in },
        onAutomaticSearchFailed: @escaping (MusicTrack, String, String) -> Void = { _, _, _ in },
        onRememberSelection: @escaping (LocalLyricsSource, MusicTrack) -> Void = { _, _ in },
        onWriteLyricsAutomatically: @escaping (MusicTrack) -> Void = { _ in }
    ) {
        self.userDefaults = userDefaults
        if let artworkScorer {
            self.artworkScorer = artworkScorer
        } else {
            @Dependency(\.artworkSimilarityScorer) var injectedArtworkScorer
            self.artworkScorer = injectedArtworkScorer
        }
        self.providerGroup = providerGroup
        self.currentTrack = currentTrack
        self.currentPlayerBundleIdentifier = currentPlayerBundleIdentifier
        self.currentLyrics = currentLyrics
        self.setCurrentLyrics = setCurrentLyrics
        self.onAutomaticSearchStarted = onAutomaticSearchStarted
        self.onAutomaticSearchFirstResultShown = onAutomaticSearchFirstResultShown
        self.onAutomaticSearchEnded = onAutomaticSearchEnded
        self.onReplenishSearchStarted = onReplenishSearchStarted
        self.onAutomaticSearchFinished = onAutomaticSearchFinished
        self.onAutomaticSearchFailed = onAutomaticSearchFailed
        self.onRememberSelection = onRememberSelection
        self.onWriteLyricsAutomatically = onWriteLyricsAutomatically
    }

    /// The candidates left to switch to once `lyrics` are on screen: none with
    /// the same timed words, and no earlier reading of the same file. Switching
    /// to that one would change nothing on screen and save it over the file,
    /// undoing an offset set since.
    public static func candidates(_ candidates: [Lyrics], otherThan lyrics: Lyrics) -> [Lyrics] {
        candidates.filter {
            $0.timedContentFingerprint != lyrics.timedContentFingerprint && !$0.showsTheSame(as: lyrics)
        }
    }

    /// Builds a search request for `track`, honoring the bracket-stripping preference.
    public func makeSearchRequest(for track: MusicTrack) -> LyricsSearchRequest {
        let title = track.title ?? ""
        let artist = track.artist ?? ""
        let searchTitle = settingsSnapshot.current.general.stripSearchTitleBracketsEnabled ? title.strippingBrackets : title
        return LyricsSearchRequest(
            searchTerm: .info(title: searchTitle, artist: artist),
            duration: track.duration ?? 0,
            limit: 5,
            userInfo: [:]
        )
    }

    /// Cancels both automatic and next-candidate replenish searches.
    public func cancelSearches() {
        searchTask?.cancel()
        candidateReplenishTask?.cancel()
    }

    /// Resets per-track search and pool state when the playing track changes.
    public func resetForTrackChange(newTrackIdentifier: String?) {
        searchTask?.cancel()
        automaticSearchTrackIdentifier = nil
        candidateReplenishTask?.cancel()
        candidateReplenishTask = nil
        candidatePool.removeAll()
        selectionIsPinned = false
        candidatePoolTrackIdentifier = newTrackIdentifier
    }

    /// Makes `lyrics` the pool's sole member (used by local lookup paths).
    public func adoptAsSoleCandidate(_ lyrics: Lyrics) {
        candidatePool.replaceAll(with: [lyrics], selecting: lyrics)
    }

    /// Puts `lyrics`, read again from a file the user has edited, in the place
    /// of the candidate on screen. Call it before they go on screen themselves.
    /// Going on to another candidate saves that one over the file, and only the
    /// edited lyrics in the pool can bring the edit back.
    public func replaceCandidateOnScreen(with lyrics: Lyrics) {
        reconcileCandidatePoolWithScreen()
        let onScreenLyrics = currentLyrics()
        let selectedCandidate = candidatePool.selectedCandidate
        guard candidatePool.contains(where: { $0 === onScreenLyrics }) else {
            candidatePool.replaceAll(with: candidatePool.candidates + [lyrics], selecting: lyrics)
            return
        }
        candidatePool.replaceAll(
            with: candidatePool.candidates.map { $0 === onScreenLyrics ? lyrics : $0 },
            selecting: selectedCandidate === onScreenLyrics ? lyrics : selectedCandidate
        )
    }

    /// Adopts a list the user already sorted through (search panel or Local Lyrics menu).
    public func adoptCandidates(
        _ candidates: [Lyrics],
        selecting selectedCandidate: Lyrics,
        for track: MusicTrack
    ) {
        candidatePoolTrackIdentifier = track.id
        candidatePool.replaceAll(with: candidates, selecting: selectedCandidate)
        selectionIsPinned = true
    }

    /// Starts the automatic online search for `track`.
    public func startAutomaticSearch(for track: MusicTrack, title: String, artist: String) {
        let request = makeSearchRequest(for: track)
        onAutomaticSearchStarted(request)

        searchRequest = request
        automaticSearchTrackIdentifier = track.id
        searchTask = Task { @MainActor in
            do {
                let window = settingsSnapshot.current.lyricsSources.lyricsPriorityWindow
                var firstReceived = false
                var collectionStart: Date?

                let completion = try await LyricsSearchCompletion.consume(providerGroup().lyrics(for: request)) { lyrics in
                    if !firstReceived {
                        self.onAutomaticSearchFirstResultShown(request, Date().addingTimeInterval(window))
                        self.lyricsReceived(lyrics: lyrics)
                        if let current = self.currentLyrics(), current === lyrics {
                            firstReceived = true
                            collectionStart = Date()
                        }
                        return
                    }

                    let lyricsIsRecovered = lyrics.isFromSearchPlugin
                    let timeSinceFirstResult = collectionStart.map { Date().timeIntervalSince($0) } ?? .infinity
                    lyrics.arrivedAfterPriorityWindow = !(timeSinceFirstResult <= window || lyricsIsRecovered)
                    lyrics.timeSinceFirstResult = timeSinceFirstResult
                    self.lyricsReceived(lyrics: lyrics)
                }

                onAutomaticSearchEnded(request)
                guard completion == .finished else { return }
                onAutomaticSearchFinished(track, title, artist)
            } catch {
                #log(.error, "Failed to fetch lyrics: \(error.localizedDescription, privacy: .public)")
                onAutomaticSearchEnded(request)
                guard !Task.isCancelled else { return }
                onAutomaticSearchFailed(track, title, artist)
            }
        }
    }

    /// Whether an automatic search should be retried now that Apple Music joined.
    public func shouldRetryAutomaticSearch(forTrackIdentifier trackIdentifier: String) -> Bool {
        automaticSearchTrackIdentifier == trackIdentifier &&
            currentLyrics() == nil &&
            !selectionIsPinned
    }

    /// Processes a single search result into the candidate pool and optionally
    /// promotes it to screen according to priority and pinning rules.
    public func lyricsReceived(lyrics: Lyrics) {
        guard let request = searchRequest,
              lyrics.metadata.request?.id == request.id,
              let track = currentTrack() else {
            return
        }
        if settingsSnapshot.current.general.strictSearchEnabled, !lyrics.isMatched() {
            return
        }

        lyrics.associateWithTrack(track)
        lyrics.applyQQMusicKanaFurigana()
        lyrics.filtrate()
        lyrics.recognizeLanguage()
        lyrics.metadata.needsPersist = true
        lyrics.markPlayerLyricsSource(playerBundleIdentifier: currentPlayerBundleIdentifier())
        lyrics.cacheQualityBeforeDisplay()

        guard insertIntoCandidatePool(lyrics, for: track) else {
            return
        }
        scheduleArtworkScoring(for: lyrics, against: track)

        let displayed = currentLyrics()
        guard LyricsDisplayEligibilityPolicy.shouldReplaceDisplayed(
            selectionIsPinned: selectionIsPinned,
            candidateIsTooLate: isTooLate(lyrics, toReplace: displayed),
            displayedIsRecovered: displayed?.isFromSearchPlugin,
            candidateIsRecovered: lyrics.isFromSearchPlugin,
            candidateOutranksDisplayed: displayed.map { lyricsHasHigherPriority(lyrics, over: $0) } ?? true
        ) else {
            return
        }

        setCurrentLyrics(lyrics)
        candidatePool.selectCandidate(identicalTo: lyrics)
    }

    /// Whether `lyrics` came too late to take the screen from `displayed`.
    /// Both ways onto the screen ask this: arriving, and moving up once the
    /// cover has been compared.
    private func isTooLate(_ lyrics: Lyrics, toReplace displayed: Lyrics?) -> Bool {
        guard lyrics.arrivedAfterPriorityWindow else { return false }
        guard let displayed else { return true }
        return !LyricsDisplayEligibilityPolicy.lateResultMayReplaceDisplayed(
            candidateHasWordTiming: lyrics.hasWordTiming,
            displayedHasWordTiming: displayed.hasWordTiming,
            timeSinceFirstResult: lyrics.timeSinceFirstResult
        )
    }

    /// Inserts `lyrics` into the pool if it belongs to the active track and is
    /// not a content duplicate of an existing candidate.
    @discardableResult
    public func insertIntoCandidatePool(_ lyrics: Lyrics, for track: MusicTrack) -> Bool {
        guard candidatePoolTrackIdentifier == track.id else {
            return false
        }
        let fingerprint = lyrics.timedContentFingerprint
        guard !candidatePool.contains(where: { $0.timedContentFingerprint == fingerprint }) else {
            return false
        }
        candidatePool.insert(lyrics)
        return true
    }

    /// Moves onto the next candidate for the current track, wrapping around at
    /// the end or running a replenish search when the pool has fewer than two.
    public func advanceToNextCandidate() {
        guard let track = currentTrack() else {
            switchOutcomesSubject.send(.unavailable)
            return
        }
        guard LyricsResultsApplication(
            resultsFoundFor: candidatePoolTrackIdentifier,
            whilePlaying: track.id
        ) == .currentTrack else {
            switchOutcomesSubject.send(.unavailable)
            return
        }
        reconcileCandidatePoolWithScreen()
        guard candidatePool.count >= 2, let nextCandidate = candidatePool.advanceSelection() else {
            startCandidateReplenishSearch(for: track)
            return
        }
        applyUserPickedCandidate(nextCandidate, for: track)
        switchOutcomesSubject.send(.switched(
            position: (candidatePool.selectedIndex ?? 0) + 1,
            total: candidatePool.count,
            service: nextCandidate.metadata.service
        ))
    }

    /// Replaces an untranslated pool entry with its translated screen copy
    /// before inspecting or cycling the pool.
    public func reconcileCandidatePoolWithScreen() {
        guard let onScreenLyrics = currentLyrics(),
              !candidatePool.contains(where: { $0 === onScreenLyrics }) else {
            return
        }
        let onScreenFingerprint = onScreenLyrics.timedContentFingerprint
        guard let original = candidatePool.candidates.first(where: {
            $0.timedContentFingerprint == onScreenFingerprint
        }) else {
            return
        }
        candidatePool.replaceCandidate(identicalTo: original, with: onScreenLyrics)
    }

    private func startCandidateReplenishSearch(for track: MusicTrack) {
        guard candidateReplenishTask == nil else {
            switchOutcomesSubject.send(.searching)
            return
        }
        candidatePoolTrackIdentifier = track.id
        let onScreenLyrics = currentLyrics()
        if let onScreenLyrics, !candidatePool.contains(where: { $0 === onScreenLyrics }) {
            candidatePool.insert(onScreenLyrics)
            candidatePool.selectCandidate(identicalTo: onScreenLyrics)
        }
        let onScreenFingerprint = onScreenLyrics?.timedContentFingerprint
        let request = makeSearchRequest(for: track)
        searchRequest = request
        onReplenishSearchStarted(request)
        switchOutcomesSubject.send(.searching)

        candidateReplenishTask = Task { @MainActor in
            defer { candidateReplenishTask = nil }
            var hasSwitched = false
            do {
                let completion = try await LyricsSearchCompletion.consume(providerGroup().lyrics(for: request)) { lyrics in
                    self.lyricsReceived(lyrics: lyrics)
                    guard !hasSwitched,
                          self.currentTrack()?.id == track.id,
                          let firstDifferentCandidate = self.candidatePool.candidates.first(where: {
                              $0.timedContentFingerprint != onScreenFingerprint
                          }) else {
                        return
                    }
                    hasSwitched = true
                    self.applyUserPickedCandidate(firstDifferentCandidate, for: track)
                    self.switchOutcomesSubject.send(.switched(
                        position: (self.candidatePool.selectedIndex ?? 0) + 1,
                        total: self.candidatePool.count,
                        service: firstDifferentCandidate.metadata.service
                    ))
                }
                guard completion == .finished else { return }
            } catch {
                #log(.error, "Failed to fetch replenish candidates: \(error.localizedDescription, privacy: .public)")
                guard !Task.isCancelled else { return }
            }
            if !hasSwitched {
                switchOutcomesSubject.send(.exhausted)
            }
        }
    }

    private func applyUserPickedCandidate(_ lyrics: Lyrics, for track: MusicTrack) {
        selectionIsPinned = true
        candidatePool.selectCandidate(identicalTo: lyrics)

        LyricsSearchRejections(userDefaults: userDefaults).liftTrack(track)

        let didPersist = performOnLyricsDisplayQueue {
            lyrics.associateWithTrack(track)
            lyrics.markAsUserPicked(origin: .nextCandidate)
            lyrics.metadata.needsPersist = true
            setCurrentLyrics(lyrics)
            // The candidates share one file. Going through them may replace
            // lyrics, which are among them and can be gone back to, but not
            // text that never could be.
            let replacesReadableFile = lyrics.persistDestination.map {
                !LyricsFileRevisions.holdsUnreadableText(at: $0.fileURL)
            } ?? true
            return lyrics.persist(asHandPick: replacesReadableFile)
        }
        if didPersist, let persistedURL = lyrics.metadata.localURL {
            onRememberSelection(.file(persistedURL), track)
        }
        if settingsSnapshot.current.lab.writeToiTunesAutomatically {
            onWriteLyricsAutomatically(track)
        }
    }

    private func scheduleArtworkScoring(for lyrics: Lyrics, against track: MusicTrack) {
        guard settingsSnapshot.current.lyricsSources.artworkSimilarityBoostEnabled,
              let url = lyrics.metadata.artworkURL else { return }
        let scoredTrackIdentifier = track.id
        Task { [weak self] in
            guard let self else { return }
            let matched = await self.artworkScorer.matches(artworkURL: url)
            guard matched else { return }
            await self.applyArtworkBonus(to: lyrics, scoredTrackIdentifier: scoredTrackIdentifier)
        }
    }

    @MainActor
    public func applyArtworkBonus(to lyrics: Lyrics, scoredTrackIdentifier: String) {
        guard currentTrack()?.id == scoredTrackIdentifier else { return }
        reconcileCandidatePoolWithScreen()
        let scoredLyrics: Lyrics
        if let current = currentLyrics(), current !== lyrics,
           current.timedContentFingerprint == lyrics.timedContentFingerprint {
            scoredLyrics = current
        } else {
            scoredLyrics = lyrics
        }
        performOnLyricsDisplayQueue {
            scoredLyrics.artworkMatchBonus = ArtworkSimilarityScorer.matchBonus
        }
        candidatePool.resort()
        guard let displayed = currentLyrics(), displayed !== scoredLyrics,
              LyricsDisplayEligibilityPolicy.shouldReplaceDisplayed(
                  selectionIsPinned: selectionIsPinned,
                  candidateIsTooLate: isTooLate(scoredLyrics, toReplace: displayed),
                  displayedIsRecovered: displayed.isFromSearchPlugin,
                  candidateIsRecovered: scoredLyrics.isFromSearchPlugin,
                  candidateOutranksDisplayed: ranksInPool(scoredLyrics, above: displayed)
              ) else {
            return
        }
        setCurrentLyrics(scoredLyrics)
        candidatePool.selectCandidate(identicalTo: scoredLyrics)
    }

    /// Whether the pool lists `lyrics` above `displayed`. Of two that score the
    /// same it lists the first to arrive first. Comparing the scores alone
    /// would leave the one whose cover was downloaded first on screen: its
    /// bonus put it there, and the other one's only draws level.
    private func ranksInPool(_ lyrics: Lyrics, above displayed: Lyrics) -> Bool {
        guard let rank = candidatePool.candidates.firstIndex(where: { $0 === lyrics }),
              let displayedRank = candidatePool.candidates.firstIndex(where: { $0 === displayed }) else {
            return lyricsHasHigherPriority(lyrics, over: displayed)
        }
        return rank < displayedRank
    }
}
