import Dependencies
import Foundation
import LyricsAppCore
import LyricsFoundation
import LyricsSettings
import MusicPlayer
import Testing

@Suite("LyricsLineSynchronizer")
struct LyricsLineSynchronizerTests {
    @Test("zero-time pause preserves the displayed line index and cancels pending schedule")
    func zeroTimePausePreservesCurrentLine() throws {
        let snapshot = SettingsSnapshot()
        try withDependencies {
            $0.settingsSnapshot = SettingsSnapshotReader(snapshot)
        } operation: {
            let lyrics = try #require(Lyrics("""
            [00:05.00]First line
            [00:15.00]Second line
            """))
            let synchronizer = LyricsLineSynchronizer()
            var reportedIndices: [Int?] = []

            let preservedInitial = synchronizer.handlePlaybackStateChange(
                .playing(start: Date().addingTimeInterval(-10)),
                currentLyrics: lyrics,
                currentLineIndex: nil,
                hasCurrentTrack: true,
                trackDuration: 60,
                onLineIndexChanged: { reportedIndices.append($0) },
                reschedule: {}
            )
            #expect(!preservedInitial)
            #expect(reportedIndices == [0])
            #expect(synchronizer.currentLineCheckSchedule != nil)

            let preservedOnZeroPause = synchronizer.handlePlaybackStateChange(
                .paused(time: 0),
                currentLyrics: lyrics,
                currentLineIndex: 0,
                hasCurrentTrack: true,
                trackDuration: 60,
                onLineIndexChanged: { reportedIndices.append($0) },
                reschedule: {}
            )
            #expect(preservedOnZeroPause)
            #expect(reportedIndices == [0])
            #expect(synchronizer.currentLineCheckSchedule == nil)
        }
    }

    @Test("lastLineCheckDelay snaps near track end for repeat-one wrap and caps at one second")
    func lastLineCheckDelayBoundaries() {
        let gracePeriod = PlaybackState.lyricsRepeatWrapGracePeriod
        let nearEndDelay = LyricsLineSynchronizer.lastLineCheckDelay(
            playbackTime: 100.0,
            trackDuration: 100.2
        )
        #expect(abs(nearEndDelay - (0.2 + gracePeriod)) < 0.0001)

        #expect(LyricsLineSynchronizer.lastLineCheckDelay(playbackTime: 50, trackDuration: 100) == 1)
        #expect(LyricsLineSynchronizer.lastLineCheckDelay(playbackTime: 105, trackDuration: 100) == 1)
        #expect(LyricsLineSynchronizer.lastLineCheckDelay(playbackTime: 10, trackDuration: nil) == 1)
        #expect(LyricsLineSynchronizer.lastLineCheckDelay(playbackTime: .nan, trackDuration: 100) == 1)
    }

    @Test("Lyrics.adjustedOffset and adjustedTimeDelay read the injected playbackRouteOffsets dependency")
    func adjustedOffsetUsesInjectedPlaybackRouteOffsetsDependency() throws {
        var snapshot = SettingsSnapshot()
        snapshot.general.globalLyricsOffset = 250
        try withDependencies {
            $0.settingsSnapshot = SettingsSnapshotReader(snapshot)
            $0.playbackRouteOffsets = .fixed(offset: 1200)
        } operation: {
            let lyrics = try #require(Lyrics("""
            [offset:100]
            [00:05.00]Sample line
            """))
            #expect(lyrics.adjustedOffset == 1550)
            #expect(abs(lyrics.adjustedTimeDelay - 1.55) < 0.0001)
        }
    }
}
