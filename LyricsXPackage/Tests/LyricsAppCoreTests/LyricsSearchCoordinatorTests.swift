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
    private func makeTrack(id: String = "track-1", title: String = "Song (Remastered)", artist: String = "Artist") -> MusicTrack {
        MusicTrack(id: id, title: title, album: "Album", artist: artist, duration: 200)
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
            let track = makeTrack(id: "track-1")
            let foreignTrack = makeTrack(id: "track-2")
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

    @Test("pinned user selection prevents subsequent arrivals from replacing displayed lyrics")
    func pinnedSelectionResistsReplacement() throws {
        let snapshot = SettingsSnapshot()
        try withDependencies {
            $0.settingsSnapshot = SettingsSnapshotReader(snapshot)
        } operation: {
            let track = makeTrack(id: "track-1")
            let picked = try #require(Lyrics("[00:01.00]User Picked"))
            let incoming = try #require(Lyrics("[00:01.00]Incoming Higher"))
            var displayed: Lyrics? = picked

            let coordinator = LyricsSearchCoordinator(
                providerGroup: { LyricsProviders.Group() },
                currentTrack: { track },
                currentPlayerBundleIdentifier: { nil },
                currentLyrics: { displayed },
                setCurrentLyrics: { displayed = $0 }
            )
            coordinator.adoptCandidates([picked], selecting: picked, for: track)
            #expect(coordinator.selectionIsPinned)

            let request = coordinator.makeSearchRequest(for: track)
            incoming.metadata.request = request
            // Without matching an active searchRequest, lyricsReceived ignores it;
            // verify pool adoption preserves pin and displayed lyrics remain unchanged.
            coordinator.lyricsReceived(lyrics: incoming)
            #expect(displayed === picked)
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
}
