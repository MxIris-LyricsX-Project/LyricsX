import Foundation
import LyricsAppCore
import LyricsFoundation
import LyricsUtilities
import MusicPlayer
import Testing

/// The end of a track whose lyrics are embedded in Music, with a stand-in for
/// the song in Music.
@Suite("Writing an offset into Music")
struct EmbeddedLyricsOffsetWriteBackTests {
    private let originalText = "[offset:100]\n[00:10.000]Line\n[00:10.000][tr:zh-Hans]译文\n[00:12.500]Next"

    /// Plays the song once with an adjustment to `offset`, then waits for the
    /// write and what follows it.
    private func playOnce(
        _ environment: LyricsOffsetTestEnvironment,
        song: FakeMusicSong,
        offset: Int,
        writesBackToMusic: Bool = true,
        hasLocalFile: Bool = true,
        songIsFound: Bool = true,
        musicIsRunning: Bool = true,
        replace: ((String) -> Void)? = nil,
        beforeTrackEnds: () -> Void = {}
    ) throws {
        try environment.withSettings(writesBackToMusic: writesBackToMusic) {
            let writer = MusicLyricsWriter(
                userDefaults: environment.userDefaults,
                lyricsField: { _ in
                    guard songIsFound else { return nil }
                    return MusicLyricsWriter.LyricsField(
                        hasLocalFile: { hasLocalFile },
                        read: { song.lyrics },
                        replace: replace ?? { song.lyrics = $0 }
                    )
                },
                musicIsRunning: { musicIsRunning }
            )
            let coordinator = TrackLyricsOffsetCoordinator(
                musicWriter: writer,
                userDefaults: environment.userDefaults,
                activePlayerName: { .appleMusic }
            )
            let track = environment.track(embeddedIn: song)
            let loaded = try environment.load(track)
            performOnLyricsDisplayQueue {
                coordinator.display(loaded, for: track)
                loaded.lyrics.offset = offset
                coordinator.recordAdjustment(offset, on: loaded.lyrics, trackIdentifier: track.id)
            }
            beforeTrackEnds()
            performOnLyricsDisplayQueue { coordinator.finishTrack(displaying: loaded.lyrics) }
            writer.scriptingQueue.sync {}
            performOnLyricsDisplayQueue {}
        }
    }

    private func remembersAnOffset(_ environment: LyricsOffsetTestEnvironment) -> Bool {
        !environment.userDefaults[.trackLyricsOffsets].isEmpty
    }

    @Test("moves the line times, drops the tag, and forgets the adjustment once Music holds it")
    func writesTheOffsetIntoMusic() throws {
        let environment = try LyricsOffsetTestEnvironment()
        let song = FakeMusicSong(lyrics: originalText)
        try playOnce(environment, song: song, offset: -500)

        #expect(song.lyrics == "[00:10.500]Line\n[00:10.500][tr:zh-Hans]译文\n[00:13.000]Next")
        #expect(!remembersAnOffset(environment))
    }

    @Test("writes nothing while the switch is off, and keeps the adjustment")
    func theSwitchGuardsMusic() throws {
        let environment = try LyricsOffsetTestEnvironment()
        let song = FakeMusicSong(lyrics: originalText)
        try playOnce(environment, song: song, offset: -500, writesBackToMusic: false)

        #expect(song.lyrics == originalText)
        #expect(remembersAnOffset(environment))
    }

    @Test("writes nothing when the offset is the lyrics' own")
    func anUnchangedOffsetWritesNothing() throws {
        let environment = try LyricsOffsetTestEnvironment()
        let song = FakeMusicSong(lyrics: originalText)
        try playOnce(environment, song: song, offset: 100)
        #expect(song.lyrics == originalText)
    }

    @Test("a streamed song, or one Music no longer finds, is left alone", arguments: [(false, true), (true, false)])
    func songsThatCannotBeWrittenKeepTheAdjustment(hasLocalFile: Bool, songIsFound: Bool) throws {
        let environment = try LyricsOffsetTestEnvironment()
        let song = FakeMusicSong(lyrics: originalText)
        try playOnce(environment, song: song, offset: -500, hasLocalFile: hasLocalFile, songIsFound: songIsFound)

        #expect(song.lyrics == originalText)
        #expect(remembersAnOffset(environment))
    }

    /// Quitting Music ends the track; an Apple Event sent then launches it again.
    @Test("sends Music nothing once it has quit")
    func aQuitMusicIsNotLaunchedAgain() throws {
        let environment = try LyricsOffsetTestEnvironment()
        let song = FakeMusicSong(lyrics: originalText)
        try playOnce(environment, song: song, offset: -500, musicIsRunning: false)

        #expect(song.lyrics == originalText)
        #expect(remembersAnOffset(environment))
    }

    @Test("lyrics edited in Music during the song are not overwritten")
    func editedLyricsAreLeftAlone() throws {
        let environment = try LyricsOffsetTestEnvironment()
        let song = FakeMusicSong(lyrics: originalText)
        let editedText = originalText + "\n[00:20.000]Added"
        try playOnce(environment, song: song, offset: -500, beforeTrackEnds: { song.lyrics = editedText })

        #expect(song.lyrics == editedText)
        #expect(remembersAnOffset(environment))
    }

    @Test("a write Music ignored keeps the adjustment for the next time")
    func anIgnoredWriteKeepsTheAdjustment() throws {
        let environment = try LyricsOffsetTestEnvironment()
        let song = FakeMusicSong(lyrics: originalText)
        try playOnce(environment, song: song, offset: -500, replace: { _ in })
        #expect(remembersAnOffset(environment))
    }

    /// LyricsX may overwrite and take back what it wrote; shifting the user's
    /// own lyrics must not turn them into that.
    @Test("shifting the user's lyrics does not make them LyricsX's", arguments: [true, false])
    func ownershipFollowsTheOriginalText(lyricsXWroteIt: Bool) throws {
        let environment = try LyricsOffsetTestEnvironment()
        let song = FakeMusicSong(lyrics: originalText)
        if lyricsXWroteIt {
            environment.userDefaults[.lyricsWrittenToMusic] = MusicLyricsWriteRecord.recording(
                originalText, forTrackId: "TRACK", in: [:], at: Date()
            )
        }
        try playOnce(environment, song: song, offset: -500)

        #expect(MusicLyricsWriteRecord.lyricsXWrote(
            song.lyrics,
            forTrackId: "TRACK",
            in: environment.userDefaults[.lyricsWrittenToMusic]
        ) == lyricsXWroteIt)
    }

    /// Rejecting lyrics used to compare Music's field with the lyrics on screen
    /// too, and those can be the user's own, read from that very field.
    @Test("rejecting lyrics empties the field only of what LyricsX wrote", arguments: [true, false])
    func onlyRecordedWritesAreTakenBack(lyricsXWroteIt: Bool) throws {
        let environment = try LyricsOffsetTestEnvironment()
        let song = FakeMusicSong(lyrics: originalText)
        if lyricsXWroteIt {
            environment.userDefaults[.lyricsWrittenToMusic] = MusicLyricsWriteRecord.recording(
                originalText, forTrackId: "TRACK", in: [:], at: Date()
            )
        }
        let writer = MusicLyricsWriter(userDefaults: environment.userDefaults)
        writer.takeBackLyrics(
            from: MusicLyricsWriter.LyricsField(
                hasLocalFile: { true },
                read: { song.lyrics },
                replace: { song.lyrics = $0 }
            ),
            forTrackIdentifier: "TRACK"
        )
        #expect(song.lyrics == (lyricsXWroteIt ? "" : originalText))
    }

    @Test("plain LRC written into Music carries the offset in its times, or a tag when lines would meet")
    func plainLRCExportShiftsTimes() throws {
        func plainLRC(_ text: String) throws -> String {
            try MusicLyricsWriter.formattedMusicLyricsContent(
                for: #require(Lyrics(text)),
                convertToPlainLRC: true,
                includeTranslation: false
            )
        }
        #expect(try plainLRC("[offset:500]\n[00:10.000]Line") == "[00:09.500]Line")
        #expect(try plainLRC("[offset:500]\n[00:00.000]Title\n[00:00.500]Line") == "[offset:500]\n[00:00.000]Title\n[00:00.500]Line")
    }
}
