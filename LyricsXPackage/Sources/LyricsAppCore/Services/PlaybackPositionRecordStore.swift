import Foundation
import GenericID
import MusicPlayer

/// Keeps where the current track is between launches, so that LyricsX updated
/// or started again halfway through a song goes on from the position it had.
/// `Documentations/Internal/PlaybackPosition.md` says why the system's own
/// report is not enough.
struct PlaybackPositionRecordStore {
    private let userDefaults: UserDefaults

    init(userDefaults: UserDefaults = defaults) {
        self.userDefaults = userDefaults
    }

    func load() -> MusicPlayers.SystemMedia.PositionRecord? {
        guard let storedRecord = userDefaults[.playbackPositionRecord] else { return nil }
        return try? JSONDecoder().decode(MusicPlayers.SystemMedia.PositionRecord.self, from: storedRecord)
    }

    func save(_ positionRecord: MusicPlayers.SystemMedia.PositionRecord) {
        userDefaults[.playbackPositionRecord] = try? JSONEncoder().encode(positionRecord)
    }
}
