import Foundation
import LyricsAppCore
import LyricsFoundation
import LyricsUtilities
import MusicPlayer
import Testing

/// Up to 1.12.0 a track its player gave no identifier (QQ Music's) went by its
/// title and album alone, and the preferences hold records under that name. It
/// now names the artist too; what the user set for the track has to last, and
/// what they set for another artist's song of the same name must not show up.
@Suite("Records of a track from before its identifier named the artist")
struct TrackRecordsWithoutArtistTests {
    private let identifierWithoutArtist = "NowPlaying-Song-Song"
    private let cover = Self.track(by: "Cover Artist")
    private let original = Self.track(by: "Original Artist")

    private static func track(by artist: String) -> MusicTrack {
        MusicTrack(id: "NowPlaying-Song-\(artist)-Song", title: "Song", album: "Song", artist: artist)
    }

    private func saveLyrics(
        _ text: String,
        for track: MusicTrack,
        fileExtension: String = "lrcx",
        in environment: LyricsOffsetTestEnvironment
    ) throws -> URL {
        let artist = try #require(track.artist)
        let fileURL = environment.libraryFolderURL.appending(path: "Song - \(artist).\(fileExtension)")
        try text.write(to: fileURL, atomically: true, encoding: .utf8)
        return fileURL
    }

    private func userSelectedLyrics(
        for track: MusicTrack,
        in environment: LyricsOffsetTestEnvironment
    ) throws -> Lyrics? {
        let artist = try #require(track.artist)
        return try environment.withSettings {
            environment.library.loadUserSelectedLyrics(for: track, title: "Song", artist: artist)?.lyrics
        }
    }

    @Test("lyrics picked by hand still show for the track they were picked for")
    func handPickLasts() throws {
        let environment = try LyricsOffsetTestEnvironment()
        let fileURL = try saveLyrics("[00:10.000]Cover", for: cover, in: environment)
        environment.userDefaults[.lyricsSelectionOverrides] = [identifierWithoutArtist: "1700000000.0\t\(fileURL.path)"]

        #expect(try userSelectedLyrics(for: cover, in: environment)?.lines.first?.content == "Cover")
    }

    @Test("lyrics picked by hand do not show for another artist's song of the same name")
    func handPickStaysWithItsArtist() throws {
        let environment = try LyricsOffsetTestEnvironment()
        let fileURL = try saveLyrics("[00:10.000]Cover", for: cover, in: environment)
        environment.userDefaults[.lyricsSelectionOverrides] = [identifierWithoutArtist: "1700000000.0\t\(fileURL.path)"]

        #expect(try userSelectedLyrics(for: original, in: environment) == nil)
    }

    /// The new pick is the file the automatic lookup finds anyway, so it needs
    /// no record; the old one must not come back in its place.
    @Test("a new hand pick replaces the old one")
    func newHandPickReplacesTheOldOne() throws {
        let environment = try LyricsOffsetTestEnvironment()
        let earlierPickURL = try saveLyrics("[00:10.000]Earlier", for: cover, fileExtension: "lrc", in: environment)
        let laterPickURL = try saveLyrics("[00:10.000]Later", for: cover, in: environment)
        environment.userDefaults[.lyricsSelectionOverrides] = [
            identifierWithoutArtist: "1700000000.0\t\(earlierPickURL.path)",
        ]

        try environment.withSettings {
            let scriptingQueue = DispatchQueue(label: "TrackRecordsWithoutArtistTests")
            let library = LyricsLibraryRepository(
                scriptingQueue: scriptingQueue,
                userDefaults: environment.userDefaults,
                musicIsPlaying: { _ in true }
            )
            library.rememberSelection(.file(laterPickURL), for: cover)
            scriptingQueue.sync {}
        }

        #expect(try userSelectedLyrics(for: cover, in: environment)?.lines.first?.content != "Earlier")
    }

    @Test("a track marked as having wrong lyrics stays marked, and can be unmarked")
    func rejectionLastsAndLifts() throws {
        let environment = try LyricsOffsetTestEnvironment()
        environment.userDefaults[.noSearchingTrackIds] = [identifierWithoutArtist]
        let rejections = LyricsSearchRejections(userDefaults: environment.userDefaults)
        #expect(rejections.containsTrack(cover))

        rejections.liftTrack(cover)

        #expect(!rejections.containsTrack(cover))
        #expect(environment.userDefaults[.noSearchingTrackIds].isEmpty)
    }

    @Test("a track marked from now on leaves another artist's song of the same name alone")
    func newRejectionStaysWithItsArtist() throws {
        let environment = try LyricsOffsetTestEnvironment()
        let rejections = LyricsSearchRejections(userDefaults: environment.userDefaults)

        rejections.rejectTrack(cover)

        #expect(rejections.containsTrack(cover))
        #expect(!rejections.containsTrack(original))
    }

    @Test("an offset set for the track's lyrics still applies, and can be set back")
    func offsetLasts() throws {
        let environment = try LyricsOffsetTestEnvironment()
        _ = try saveLyrics("[00:10.000]Cover", for: cover, in: environment)
        let coordinator = TrackLyricsOffsetCoordinator(
            musicWriter: MusicLyricsWriter(
                userDefaults: environment.userDefaults,
                lyricsField: { _ in nil },
                musicIsRunning: { true }
            ),
            userDefaults: environment.userDefaults,
            activePlayerName: { nil }
        )
        func display() throws -> LoadedLocalLyrics {
            let lookupResult = environment.library.automaticLocalLookup(for: cover, title: "Song", artist: "Cover Artist")
            let loaded = try #require(lookupResult).loaded
            performOnLyricsDisplayQueue { coordinator.display(loaded, for: cover) }
            return loaded
        }
        try environment.withSettings {
            let source = try display().source
            var offsets = TrackLyricsOffsets()
            #expect(offsets.recordAdjustment(300, for: identifierWithoutArtist, source: source, at: Date()))
            environment.userDefaults[.trackLyricsOffsets] = offsets.table

            let lyrics = try display().lyrics
            #expect(lyrics.offset == 300)

            performOnLyricsDisplayQueue {
                lyrics.offset = 0
                coordinator.recordAdjustment(0, on: lyrics, trackIdentifier: cover.id)
            }
            #expect(try display().lyrics.offset == 0)
        }
    }
}
