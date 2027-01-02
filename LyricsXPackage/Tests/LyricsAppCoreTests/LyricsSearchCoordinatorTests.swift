import Combine
import Dependencies
import Foundation
import LyricsAppCore
import LyricsFoundation
import LyricsSettings
import MusicPlayer
import Testing

@Suite("LyricsSearchCoordinator")
struct LyricsSearchCoordinatorTests {
    private final class PendingLyricsProvider: LyricsProvider, @unchecked Sendable {
        var isAuthorized: Bool {
            get async { true }
        }

        func lyrics(for request: LyricsSearchRequest) -> AsyncThrowingStream<Lyrics, Error> {
            AsyncThrowingStream { continuation in
                continuation.onTermination = { _ in }
            }
        }
    }

    private func makeTrack(
        identifier: String = "track-1",
        title: String = "Song (Remastered)",
        artist: String = "Artist"
    ) -> MusicTrack {
        MusicTrack(id: identifier, title: title, album: "Album", artist: artist, duration: 200)
    }

    @Test("makeSearchRequest strips bracketed suffixes when stripSearchTitleBracketsEnabled is on")
    func makeSearchRequestStripsBrackets() {
        var snapshot = SettingsSnapshot()
        snapshot.general.stripSearchTitleBracketsEnabled = true
        withDependencies {
            $0.settingsSnapshot = SettingsSnapshotReader(snapshot)
        } operation: {
            let coordinator = LyricsSearchCoordinator(
                providerGroup: { LyricsProviders.Group() },
                currentTrack: { nil },
                currentPlayerBundleIdentifier: { nil },
                currentLyrics: { nil },
                setCurrentLyrics: { _ in }
            )
            let request = coordinator.makeSearchRequest(for: makeTrack(title: "Title (feat. Guest)"))
            #expect(request.searchTerm == .info(title: "Title", artist: "Artist"))
        }
    }

    @Test("candidate pool rejects duplicates by timed content and rejects foreign tracks")
    func candidatePoolDeduplicatesAndFiltersForeignTracks() throws {
        let snapshot = SettingsSnapshot()
        try withDependencies {
            $0.settingsSnapshot = SettingsSnapshotReader(snapshot)
        } operation: {
            let track = makeTrack(identifier: "track-1")
            let foreignTrack = makeTrack(identifier: "track-2")
            let first = try #require(Lyrics("[00:01.00]Hello\n[00:05.00]World"))
            let duplicateContent = try #require(Lyrics("[00:01.00]Hello\n[00:05.00]World"))
            let distinct = try #require(Lyrics("[00:01.00]Hello\n[00:05.00]Different"))

            let coordinator = LyricsSearchCoordinator(
                providerGroup: { LyricsProviders.Group() },
                currentTrack: { track },
                currentPlayerBundleIdentifier: { nil },
                currentLyrics: { nil },
                setCurrentLyrics: { _ in }
            )
            coordinator.resetForTrackChange(newTrackIdentifier: track.id)

            #expect(coordinator.insertIntoCandidatePool(first, for: track))
            #expect(!coordinator.insertIntoCandidatePool(duplicateContent, for: track))
            #expect(!coordinator.insertIntoCandidatePool(distinct, for: foreignTrack))
            #expect(coordinator.insertIntoCandidatePool(distinct, for: track))
            #expect(coordinator.candidatePool.count == 2)
        }
    }

    @Test("pinned user selection accepts higher-priority arrivals into pool without replacing displayed lyrics")
    func pinnedSelectionResistsReplacement() throws {
        var snapshot = SettingsSnapshot()
        snapshot.general.strictSearchEnabled = false
        try withDependencies {
            $0.settingsSnapshot = SettingsSnapshotReader(snapshot)
        } operation: {
            let track = makeTrack(identifier: "track-1", title: "Target Song", artist: "Target Artist")
            let pendingProvider = PendingLyricsProvider()

            // Control case: an unpinned coordinator replaces `picked` when a higher-priority
            // candidate (with translation + word timing + matching metadata) arrives on the active search.
            let unpinnedPicked = try #require(Lyrics("[00:01.00]Plain line"))
            let unpinnedIncoming = try #require(Lyrics("""
            [ti:Target Song]
            [ar:Target Artist]
            [00:01.00]Better line
            [00:01.00][tr:zh-Hans]更好的译文
            [00:01.00][tt]<0,0>Better <200,7>line
            """))
            var unpinnedDisplayed: Lyrics? = unpinnedPicked
            let unpinnedCoordinator = LyricsSearchCoordinator(
                providerGroup: { pendingProvider },
                currentTrack: { track },
                currentPlayerBundleIdentifier: { nil },
                currentLyrics: { unpinnedDisplayed },
                setCurrentLyrics: { unpinnedDisplayed = $0 }
            )
            unpinnedCoordinator.resetForTrackChange(newTrackIdentifier: track.id)
            unpinnedCoordinator.adoptAsSoleCandidate(unpinnedPicked)
            unpinnedCoordinator.startAutomaticSearch(for: track, title: "Target Song", artist: "Target Artist")
            defer { unpinnedCoordinator.cancelSearches() }

            let unpinnedRequest = try #require(unpinnedCoordinator.searchRequest)
            unpinnedIncoming.metadata.request = unpinnedRequest
            unpinnedCoordinator.lyricsReceived(lyrics: unpinnedIncoming)
            #expect(unpinnedCoordinator.candidatePool.count == 2)
            #expect(unpinnedDisplayed === unpinnedIncoming)

            // Pinned case: identical higher-priority candidate enters the pool, but displayed lyrics stay pinned.
            let pinnedPicked = try #require(Lyrics("[00:01.00]Plain line"))
            let pinnedIncoming = try #require(Lyrics("""
            [ti:Target Song]
            [ar:Target Artist]
            [00:01.00]Better line
            [00:01.00][tr:zh-Hans]更好的译文
            [00:01.00][tt]<0,0>Better <200,7>line
            """))
            var pinnedDisplayed: Lyrics? = pinnedPicked
            let pinnedCoordinator = LyricsSearchCoordinator(
                providerGroup: { pendingProvider },
                currentTrack: { track },
                currentPlayerBundleIdentifier: { nil },
                currentLyrics: { pinnedDisplayed },
                setCurrentLyrics: { pinnedDisplayed = $0 }
            )
            pinnedCoordinator.resetForTrackChange(newTrackIdentifier: track.id)
            pinnedCoordinator.startAutomaticSearch(for: track, title: "Target Song", artist: "Target Artist")
            defer { pinnedCoordinator.cancelSearches() }
            pinnedCoordinator.adoptCandidates([pinnedPicked], selecting: pinnedPicked, for: track)
            #expect(pinnedCoordinator.selectionIsPinned)

            let pinnedRequest = try #require(pinnedCoordinator.searchRequest)
            pinnedIncoming.metadata.request = pinnedRequest
            pinnedCoordinator.lyricsReceived(lyrics: pinnedIncoming)
            #expect(pinnedCoordinator.candidatePool.count == 2)
            #expect(pinnedDisplayed === pinnedPicked)
        }
    }

    /// Two versions of 曾经你说, 2027-01-02, with one cover and one score: the
    /// other version's cover was downloaded 9 ms earlier, its bonus put it on
    /// screen, and the right lyrics, level again a moment later, stayed off it.
    @Test("of two lyrics that end up level, the first found is on screen, whichever cover came first")
    @MainActor
    func coverDownloadOrderDoesNotDecideATie() throws {
        try withArtworkBonusCoordinator { coordinator, request, screen in
            let first = try lyrics("First version", for: request)
            let second = try lyrics("Second version", for: request)
            coordinator.lyricsReceived(lyrics: first)
            coordinator.lyricsReceived(lyrics: second)
            #expect(screen.lyrics === first)

            coordinator.applyArtworkBonus(to: second, scoredTrackIdentifier: "track-1")
            coordinator.applyArtworkBonus(to: first, scoredTrackIdentifier: "track-1")

            #expect(screen.lyrics === first)
            #expect(coordinator.candidatePool.candidates.first === first)
            #expect(coordinator.candidatePool.selectedCandidate === first)
        }
    }

    /// Lyrics found under the name the song really has replace the others
    /// whatever the scores say, and a matching cover is part of the score.
    @Test("a matching cover does not put lyrics over ones found under the song's own name")
    @MainActor
    func coverBonusStaysBelowNameRecovery() throws {
        try withArtworkBonusCoordinator { coordinator, request, screen in
            let localized = try lyrics("Localized name", for: request)
            let recovered = try lyrics(
                "Own name",
                for: request.derived(searchTerm: .info(title: "Target Song", artist: "Target Artist"))
            )
            coordinator.lyricsReceived(lyrics: localized)
            coordinator.lyricsReceived(lyrics: recovered)
            #expect(screen.lyrics === recovered)

            coordinator.applyArtworkBonus(to: localized, scoredTrackIdentifier: "track-1")

            #expect(screen.lyrics === recovered)
        }
    }

    /// The order the others arrived in settles their ties, also after the user
    /// edited the file of the lyrics on screen while the covers were compared.
    @Test("an edit of the lyrics on screen leaves the others in the order they arrived")
    @MainActor
    func editingTheLyricsOnScreenKeepsTheArrivalOrder() throws {
        try withArtworkBonusCoordinator { coordinator, request, screen in
            let onScreen = try lyrics(
                "Own name",
                for: request.derived(searchTerm: .info(title: "Target Song", artist: "Target Artist"))
            )
            let first = try lyrics("First version", for: request)
            let second = try lyrics("Second version", for: request)
            coordinator.lyricsReceived(lyrics: onScreen)
            coordinator.lyricsReceived(lyrics: first)
            coordinator.lyricsReceived(lyrics: second)
            #expect(screen.lyrics === onScreen)

            coordinator.applyArtworkBonus(to: second, scoredTrackIdentifier: "track-1")
            coordinator.replaceCandidateOnScreen(with: try lyrics("Own name, edited", for: request))
            coordinator.applyArtworkBonus(to: first, scoredTrackIdentifier: "track-1")

            #expect(coordinator.candidatePool.candidates.first { $0 === first || $0 === second } === first)
        }
    }

    /// A translation puts a copy of the lyrics on screen, and the cover asked
    /// for with the original may still be on its way.
    @Test("a cover compared after the lyrics were translated counts for the translation")
    @MainActor
    func coverComparedAfterTranslationCountsForTheTranslation() throws {
        try withArtworkBonusCoordinator { coordinator, request, screen in
            let first = try lyrics("First version", for: request)
            let second = try lyrics("Second version", for: request)
            coordinator.lyricsReceived(lyrics: first)
            coordinator.lyricsReceived(lyrics: second)
            let translated = try lyrics("First version", for: request)
            screen.lyrics = translated

            coordinator.applyArtworkBonus(to: second, scoredTrackIdentifier: "track-1")
            coordinator.applyArtworkBonus(to: first, scoredTrackIdentifier: "track-1")

            #expect(screen.lyrics === translated)
            #expect(coordinator.candidatePool.candidates.first === translated)
            #expect(coordinator.candidatePool.selectedCandidate === translated)
        }
    }

    @Test("a cover compared after the lyrics were edited does not bring the old text back")
    @MainActor
    func coverComparedAfterAnEditLeavesTheEditOnScreen() throws {
        try withArtworkBonusCoordinator { coordinator, request, screen in
            let original = try lyrics("As downloaded", for: request)
            coordinator.lyricsReceived(lyrics: original)
            let edited = try lyrics("As edited", for: request)
            coordinator.replaceCandidateOnScreen(with: edited)
            screen.lyrics = edited

            coordinator.applyArtworkBonus(to: original, scoredTrackIdentifier: "track-1")

            #expect(screen.lyrics === edited)
        }
    }

    @Test("a matching cover does not take the screen from lyrics the user picked")
    @MainActor
    func coverBonusLeavesPickedLyricsOnScreen() throws {
        try withArtworkBonusCoordinator { coordinator, request, screen in
            let picked = try lyrics("Picked", for: request)
            let other = try lyrics("Other", for: request)
            coordinator.lyricsReceived(lyrics: picked)
            coordinator.lyricsReceived(lyrics: other)
            coordinator.adoptCandidates(
                [picked, other],
                selecting: picked,
                for: makeTrack(title: "Target Song", artist: "Target Artist")
            )

            coordinator.applyArtworkBonus(to: other, scoredTrackIdentifier: "track-1")

            #expect(screen.lyrics === picked)
            #expect(coordinator.candidatePool.selectedCandidate === picked)
        }
    }

    @Test("a matching cover does not put lyrics on screen that came too late")
    @MainActor
    func coverBonusDoesNotExcuseLateLyrics() throws {
        try withArtworkBonusCoordinator { coordinator, request, screen in
            let onTime = try lyrics("On time", for: request)
            let late = try lyrics("Late", for: request)
            late.arrivedAfterPriorityWindow = true
            coordinator.lyricsReceived(lyrics: onTime)
            coordinator.lyricsReceived(lyrics: late)

            coordinator.applyArtworkBonus(to: late, scoredTrackIdentifier: "track-1")

            #expect(screen.lyrics === onTime)
        }
    }

    /// The cover of another version is often the very same picture, and the
    /// playing app's own source has the other versions too. Neither makes their
    /// times fit: the song is 200 s long, the other version 150 s.
    @Test("another recording earns no bonus for its cover or its source")
    @MainActor
    func anotherRecordingEarnsNoBonus() throws {
        try withArtworkBonusCoordinator { coordinator, request, screen in
            let playing = try lyrics("The playing recording", for: request)
            playing.length = 200
            let other = try lyrics("Another recording", for: request)
            other.length = 150
            coordinator.lyricsReceived(lyrics: playing)
            coordinator.lyricsReceived(lyrics: other)

            coordinator.applyArtworkBonus(to: other, scoredTrackIdentifier: "track-1")

            #expect(screen.lyrics === playing)
            #expect(effectiveArtworkBonus(other) == 0)

            for lyrics in [playing, other] {
                lyrics.metadata.service = "QQMusic"
                lyrics.markPlayerLyricsSource(playerBundleIdentifier: "com.tencent.QQMusicMac")
            }
            #expect(effectivePlayerLyricsSourceBonus(playing) > 0)
            #expect(effectivePlayerLyricsSourceBonus(other) == 0)
        }
    }

    /// Against a song of 200 s, either way round, and when a length is unknown.
    @Test("another recording is one more than 12% longer or shorter", arguments: [
        (226.0, false), (228.0, true), (177.0, false), (175.0, true), (nil, false), (0, false),
    ] as [(Double?, Bool)])
    @MainActor
    func anotherRecordingIsOneOfAnotherLength(length: Double?, isAnother: Bool) throws {
        try withArtworkBonusCoordinator { _, request, _ in
            let lyrics = try lyrics("Some line", for: request)
            lyrics.length = length
            lyrics.artworkMatchBonus = 0.15
            #expect((effectiveArtworkBonus(lyrics) == 0) == isAnother)
        }
    }

    private final class Screen {
        var lyrics: Lyrics?
    }

    private func lyrics(_ line: String, for request: LyricsSearchRequest) throws -> Lyrics {
        let lyrics = try #require(Lyrics("[ti:Target Song]\n[ar:Target Artist]\n[00:01.00]\(line)"))
        lyrics.metadata.request = request
        return lyrics
    }

    /// Runs `body` with a coordinator that is searching for the playing track
    /// and finds nothing by itself, its request, and the screen it puts lyrics on.
    @MainActor
    private func withArtworkBonusCoordinator(
        _ body: (LyricsSearchCoordinator, LyricsSearchRequest, Screen) throws -> Void
    ) throws {
        // Off by default, and then a matching cover adds nothing.
        var snapshot = SettingsSnapshot()
        snapshot.lyricsSources.artworkSimilarityBoostEnabled = true
        try withDependencies {
            $0.settingsSnapshot = SettingsSnapshotReader(snapshot)
        } operation: {
            let track = makeTrack(title: "Target Song", artist: "Target Artist")
            let pendingProvider = PendingLyricsProvider()
            let screen = Screen()
            let coordinator = LyricsSearchCoordinator(
                providerGroup: { pendingProvider },
                currentTrack: { track },
                currentPlayerBundleIdentifier: { nil },
                currentLyrics: { screen.lyrics },
                setCurrentLyrics: { screen.lyrics = $0 }
            )
            coordinator.resetForTrackChange(newTrackIdentifier: track.id)
            coordinator.startAutomaticSearch(for: track, title: "Target Song", artist: "Target Artist")
            defer { coordinator.cancelSearches() }
            try body(coordinator, try #require(coordinator.searchRequest), screen)
        }
    }

    /// Kugou's server took 13 s to connect, 2026-12-29, so its word-timed
    /// lyrics came 15 s into the song. They were first in the search panel
    /// while the screen kept QQ Music's plain lines.
    @Test("late lyrics with word timing replace lyrics without it")
    @MainActor
    func lateWordTimingReplacesPlainLines() async throws {
        let displayed = try await displayedLyrics(
            afterReceiving: Self.plainLines,
            thenLate: Self.wordTimedLines
        )
        #expect(displayed == Self.wordTimedLines)
    }

    @Test("late lyrics that bring no word timing stay off the screen, however good")
    @MainActor
    func lateBetterLyricsWithoutWordTimingStayInThePool() async throws {
        let displayed = try await displayedLyrics(
            afterReceiving: Self.plainLines,
            thenLate: Self.translatedLines
        )
        #expect(displayed == Self.plainLines)
    }

    @Test("lyrics with word timing are not replaced by late ones")
    @MainActor
    func wordTimedLyricsAreNotReplacedLate() async throws {
        let displayed = try await displayedLyrics(
            afterReceiving: Self.wordTimedLines,
            thenLate: Self.translatedWordTimedLines
        )
        #expect(displayed == Self.wordTimedLines)
    }

    @Test("late lyrics of another song stay off the screen, word timing or not")
    @MainActor
    func lateWordTimingOfAnotherSongStaysInThePool() async throws {
        let displayed = try await displayedLyrics(
            afterReceiving: Self.plainLines,
            thenLate: Self.wordTimedLinesOfAnotherSong
        )
        #expect(displayed == Self.plainLines)
    }

    private static let plainLines = """
    [ti:Target Song]
    [ar:Target Artist]
    [00:01.00]Plain line
    """

    private static let translatedLines = """
    [ti:Target Song]
    [ar:Target Artist]
    [00:01.10]Plain line
    [00:01.10][tr:zh-Hans]普通的一行
    """

    private static let wordTimedLines = """
    [ti:Target Song]
    [ar:Target Artist]
    [00:01.20]Timed line
    [00:01.20][tt]<0,0><200,6><400,10>
    """

    private static let translatedWordTimedLines = """
    [ti:Target Song]
    [ar:Target Artist]
    [00:01.30]Timed line
    [00:01.30][tr:zh-Hans]逐字的一行
    [00:01.30][tt]<0,0><200,6><400,10>
    """

    private static let wordTimedLinesOfAnotherSong = """
    [ti:Unrelated]
    [ar:Nobody]
    [00:01.40]Timed line
    [00:01.40][tt]<0,0><200,6><400,10>
    """

    /// Runs an automatic search that finds `first` and then, once the window
    /// for better results has closed, `late`. Returns which of the two texts
    /// is on screen when the search has ended.
    @MainActor
    private func displayedLyrics(afterReceiving first: String, thenLate late: String) async throws -> String? {
        var snapshot = SettingsSnapshot()
        snapshot.lyricsSources.lyricsPriorityWindow = 0
        return try await withDependencies {
            $0.settingsSnapshot = SettingsSnapshotReader(snapshot)
        } operation: {
            let track = makeTrack(title: "Target Song", artist: "Target Artist")
            let results = [try #require(Lyrics(first)), try #require(Lyrics(late))]
            var displayed: Lyrics?
            let coordinator = LyricsSearchCoordinator(
                providerGroup: { SpacedLyricsProvider(results: results) },
                currentTrack: { track },
                currentPlayerBundleIdentifier: { nil },
                currentLyrics: { displayed },
                setCurrentLyrics: { displayed = $0 }
            )
            coordinator.resetForTrackChange(newTrackIdentifier: track.id)
            coordinator.startAutomaticSearch(for: track, title: "Target Song", artist: "Target Artist")
            await coordinator.searchTask?.value

            #expect(coordinator.candidatePool.count == 2)
            return zip(results, [first, late]).first { $0.0 === displayed }?.1
        }
    }

    /// Finds its results one after the other, a moment apart.
    private struct SpacedLyricsProvider: LyricsProvider, @unchecked Sendable {
        let results: [Lyrics]

        var isAuthorized: Bool {
            get async { true }
        }

        func lyrics(for request: LyricsSearchRequest) -> AsyncThrowingStream<Lyrics, Error> {
            AsyncThrowingStream { continuation in
                Task {
                    for lyrics in results {
                        lyrics.metadata.request = request
                        continuation.yield(lyrics)
                        try? await Task.sleep(for: .milliseconds(50))
                    }
                    continuation.finish()
                }
            }
        }
    }

    @Test("advanceToNextCandidate emits unavailable when no track is playing")
    func advanceWithoutTrackEmitsUnavailable() {
        let snapshot = SettingsSnapshot()
        withDependencies {
            $0.settingsSnapshot = SettingsSnapshotReader(snapshot)
        } operation: {
            let coordinator = LyricsSearchCoordinator(
                providerGroup: { LyricsProviders.Group() },
                currentTrack: { nil },
                currentPlayerBundleIdentifier: { nil },
                currentLyrics: { nil },
                setCurrentLyrics: { _ in }
            )
            var outcomes: [LyricsCandidateSwitchOutcome] = []
            let subscription = coordinator.switchOutcomes.sink { outcomes.append($0) }
            defer { subscription.cancel() }

            coordinator.advanceToNextCandidate()
            #expect(outcomes == [.unavailable])
        }
    }

    /// A file read again after an offset went into its line times has other
    /// times than the lyrics first read from it, and shows just the same.
    /// Switching to those would save them over the file, offset and all.
    @Test("lyrics that show the same as the ones on screen are not a candidate")
    func lyricsShowingTheSameAreNotACandidate() throws {
        let onScreen = try #require(Lyrics("[00:00.000]Title\n[00:09.500]Line"))
        let firstReading = try #require(Lyrics("[offset:500]\n[00:00.300]Title\n[00:10.000]Line"))
        let sameTimes = try #require(Lyrics("[00:00.000]Title\n[00:09.500]Line"))
        let otherTiming = try #require(Lyrics("[00:00.000]Title\n[00:10.000]Line"))
        let otherWords = try #require(Lyrics("[00:00.000]Title\n[00:09.500]Another line"))

        let others = LyricsSearchCoordinator.candidates(
            [firstReading, sameTimes, otherTiming, otherWords],
            otherThan: onScreen
        )
        #expect(others.map(ObjectIdentifier.init) == [otherTiming, otherWords].map(ObjectIdentifier.init))
    }

    /// "Wrong Lyrics" pressed twice records the track twice. While a record is
    /// left, the next play stops before it looks for the lyrics picked here.
    @Test("picking another candidate lifts every rejection of the track")
    func pickingACandidateLiftsRepeatedRejections() throws {
        let environment = try LyricsOffsetTestEnvironment()
        environment.userDefaults[.noSearchingTrackIds] = ["TRACK", "OTHER", "TRACK"]
        try environment.withSettings {
            let track = environment.track()
            let first = try #require(Lyrics("[00:01.00]First"))
            let second = try #require(Lyrics("[00:01.00]Second"))
            var displayed: Lyrics? = first
            let coordinator = LyricsSearchCoordinator(
                userDefaults: environment.userDefaults,
                providerGroup: { LyricsProviders.Group() },
                currentTrack: { track },
                currentPlayerBundleIdentifier: { nil },
                currentLyrics: { displayed },
                setCurrentLyrics: { displayed = $0 }
            )
            coordinator.resetForTrackChange(newTrackIdentifier: track.id)
            coordinator.adoptCandidates([first, second], selecting: first, for: track)
            coordinator.advanceToNextCandidate()

            #expect(displayed === second)
            #expect(environment.userDefaults[.noSearchingTrackIds] == ["OTHER"])
        }
    }
}
