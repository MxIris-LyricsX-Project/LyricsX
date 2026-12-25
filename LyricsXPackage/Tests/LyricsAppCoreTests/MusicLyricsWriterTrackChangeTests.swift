import Dependencies
import Foundation
import LyricsAppCore
import LyricsFoundation
import LyricsSettings
import MusicPlayer
import Testing

/// Checking a song and writing its lyrics take several Apple Events, and Music
/// can move on to the next song between two of them. What was meant for the
/// first song then has to miss the second.
@Suite("Writing lyrics as Music moves on")
struct MusicLyricsWriterTrackChangeTests {
    private static let ownWords = "The next song's own words"

    private let firstSong = FakeMusicSong(lyrics: "", persistentID: "TRACK")
    private let nextSong = FakeMusicSong(lyrics: Self.ownWords, persistentID: "NEXT")

    /// Runs `operation` with a writer for a Music that plays `firstSong` and
    /// moves on to `nextSong` once the lyrics field has been read.
    private func withWriter(
        _ environment: LyricsOffsetTestEnvironment,
        resolvesSong: Bool = true,
        movesOn: Bool = true,
        _ operation: (MusicLyricsWriter, MusicTrack) throws -> Void
    ) rethrows {
        // An index no player has, so that no real player is asked for its track.
        var snapshot = SettingsSnapshot()
        snapshot.general.preferredPlayerIndex = 99
        try withDependencies {
            $0.settingsSnapshot = SettingsSnapshotReader(snapshot)
        } operation: {
            let reference = FakeCurrentTrackReference(playingSong: firstSong)
            reference.songAfterNextRead = movesOn ? nextSong : nil
            let track = MusicTrack(id: "TRACK", title: "Song", album: nil, artist: "Artist", originalTrack: reference)
            let player = MusicPlayers.Selected()
            player.designatedPlayer = FakeMusicPlayer(track: track)
            let writer = MusicLyricsWriter(
                userDefaults: environment.userDefaults,
                player: { player },
                lyricsField: { [firstSong] _ in
                    guard resolvesSong else { return nil }
                    return MusicLyricsWriter.LyricsField(
                        hasLocalFile: { true },
                        read: {
                            defer { reference.moveOnIfDue() }
                            return firstSong.lyrics
                        },
                        replace: { firstSong.lyrics = $0 }
                    )
                },
                musicIsRunning: { true }
            )
            try operation(writer, track)
            writer.scriptingQueue.sync {}
        }
    }

    @Test("automatic writing puts the lyrics into the song they belong to")
    func automaticWritingMissesTheNextSong() throws {
        let environment = try LyricsOffsetTestEnvironment()
        try withWriter(environment) { writer, track in
            try writer.writeLyrics(#require(Lyrics("[00:01.000]Line")), for: track, automatically: true)
        }
        #expect(nextSong.lyrics == Self.ownWords)
        #expect(firstSong.lyrics == "Line")
    }

    @Test("rejecting lyrics empties the field of the song they were written into")
    func rejectingLyricsMissesTheNextSong() throws {
        let environment = try LyricsOffsetTestEnvironment()
        firstSong.lyrics = "Written by LyricsX"
        environment.userDefaults[.lyricsWrittenToMusic] = MusicLyricsWriteRecord.recording(
            firstSong.lyrics, forTrackId: "TRACK", in: [:], at: Date()
        )
        withWriter(environment) { writer, track in
            writer.removeRejectedLyrics(of: track)
        }
        #expect(nextSong.lyrics == Self.ownWords)
        #expect(firstSong.lyrics.isEmpty)
    }

    /// Without the song itself, a write could land in the next one: only the
    /// one the user asks for goes ahead.
    @Test("a song Music does not resolve is written to by hand only", arguments: [true, false])
    func unresolvedSongsAreWrittenByHandOnly(automatically: Bool) throws {
        let environment = try LyricsOffsetTestEnvironment()
        try withWriter(environment, resolvesSong: false, movesOn: false) { writer, track in
            try writer.writeLyrics(#require(Lyrics("[00:01.000]Line")), for: track, automatically: automatically)
        }
        #expect(firstSong.lyrics == (automatically ? "" : "Line"))
    }

    /// Such as one the system reports as playing, which has no object in Music.
    @Test("a song that cannot be written to is not recorded as written")
    func songsWithoutAnObjectInMusicAreNotRecorded() throws {
        let environment = try LyricsOffsetTestEnvironment()
        var snapshot = SettingsSnapshot()
        snapshot.general.preferredPlayerIndex = 99
        try withDependencies {
            $0.settingsSnapshot = SettingsSnapshotReader(snapshot)
        } operation: {
            let track = MusicTrack(id: "TRACK", title: "Song", album: nil, artist: "Artist")
            let player = MusicPlayers.Selected()
            player.designatedPlayer = FakeMusicPlayer(track: track)
            let writer = MusicLyricsWriter(
                userDefaults: environment.userDefaults,
                player: { player },
                lyricsField: { _ in nil },
                musicIsRunning: { true }
            )
            try writer.writeLyrics(#require(Lyrics("[00:01.000]Line")), for: track, automatically: false)
            writer.scriptingQueue.sync {}
        }
        #expect(environment.userDefaults[.lyricsWrittenToMusic].isEmpty)
    }
}
