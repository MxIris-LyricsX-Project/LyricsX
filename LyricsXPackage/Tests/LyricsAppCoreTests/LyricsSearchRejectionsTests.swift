import Foundation
import LyricsAppCore
import MusicPlayer
import Testing

@Suite("Rejected tracks and albums")
struct LyricsSearchRejectionsTests {
    private let track = MusicTrack(id: "TRACK", title: "Song", album: "Album", artist: "Artist")

    @Test("rejecting twice and lifting once leaves nothing behind")
    func liftingUndoesRepeatedRejections() throws {
        let environment = try LyricsOffsetTestEnvironment()
        let rejections = LyricsSearchRejections(userDefaults: environment.userDefaults)
        for _ in 0 ..< 2 {
            rejections.rejectTrack(track)
            rejections.rejectAlbum(of: track)
        }
        #expect(rejections.containsTrack(track))
        #expect(rejections.containsAlbum(of: track))

        rejections.liftTrack(track)
        rejections.liftAlbum(of: track)
        #expect(!rejections.containsTrack(track))
        #expect(!rejections.containsAlbum(of: track))
    }

    @Test("lists earlier versions left with repeated entries are cleared whole, others stay")
    func repeatedEntriesFromEarlierVersionsAreLifted() throws {
        let environment = try LyricsOffsetTestEnvironment()
        environment.userDefaults[.noSearchingTrackIds] = ["TRACK", "OTHER", "TRACK"]
        environment.userDefaults[.noSearchingAlbumNames] = ["Album", "Other", "Album"]
        let rejections = LyricsSearchRejections(userDefaults: environment.userDefaults)
        rejections.liftTrack(track)
        rejections.liftAlbum(of: track)
        #expect(environment.userDefaults[.noSearchingTrackIds] == ["OTHER"])
        #expect(environment.userDefaults[.noSearchingAlbumNames] == ["Other"])
    }

    @Test("a track without an album has no album to reject")
    func tracksWithoutAnAlbum() throws {
        let environment = try LyricsOffsetTestEnvironment()
        let rejections = LyricsSearchRejections(userDefaults: environment.userDefaults)
        let single = MusicTrack(id: "SINGLE", title: "Song", album: nil, artist: "Artist")
        rejections.rejectAlbum(of: single)
        #expect(!rejections.containsAlbum(of: single))
        #expect(environment.userDefaults[.noSearchingAlbumNames].isEmpty)
    }
}
