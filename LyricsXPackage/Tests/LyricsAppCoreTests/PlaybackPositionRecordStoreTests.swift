import Foundation
import GenericID
@testable import LyricsAppCore
import MusicPlayer
import Testing

/// Where a song is has to outlive LyricsX, which updates itself in the middle
/// of one. When the record is used is `SystemMedia`'s business and tested in
/// MusicPlayer.
@Suite("The playback position kept between launches")
struct PlaybackPositionRecordStoreTests {
    private let environment: LyricsOffsetTestEnvironment
    private let store: PlaybackPositionRecordStore

    init() throws {
        self.environment = try LyricsOffsetTestEnvironment()
        self.store = PlaybackPositionRecordStore(userDefaults: environment.userDefaults)
    }

    @Test("a saved position is there for the next launch")
    func savedPositionIsLoaded() throws {
        let positionRecord = try Self.positionRecord(trackIdentifier: "NowPlaying-很需要-Joysaaaa-很需要")

        store.save(positionRecord)

        let nextLaunchStore = PlaybackPositionRecordStore(userDefaults: environment.userDefaults)
        #expect(nextLaunchStore.load() == positionRecord)
    }

    @Test("the latest position replaces the one before")
    func latestPositionIsLoaded() throws {
        let latestRecord = try Self.positionRecord(trackIdentifier: "Next Song")

        store.save(try Self.positionRecord(trackIdentifier: "Song"))
        store.save(latestRecord)

        #expect(store.load() == latestRecord)
    }

    @Test("nothing stored, or nothing that can be read, is no position")
    func unreadablePositionIsNone() {
        #expect(store.load() == nil)

        environment.userDefaults[.playbackPositionRecord] = Data("not a position".utf8)

        #expect(store.load() == nil)
    }

    /// Only `SystemMedia` makes records, so this one is read from what it
    /// writes. It also pins the stored form: a record an older version wrote
    /// has to be readable after the update.
    private static func positionRecord(trackIdentifier: String) throws -> MusicPlayers.SystemMedia.PositionRecord {
        let storedRecord = """
        {
            "trackIdentifier": "\(trackIdentifier)",
            "reportDate": 820200173.724304,
            "reportedElapsedTime": 53,
            "position": { "playing": { "start": 820200119.498 } }
        }
        """
        return try JSONDecoder().decode(MusicPlayers.SystemMedia.PositionRecord.self, from: Data(storedRecord.utf8))
    }
}
