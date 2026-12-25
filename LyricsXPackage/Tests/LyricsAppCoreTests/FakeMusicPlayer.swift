import Combine
import Foundation
import MusicPlayer

/// Stands in for Music and plays whatever song a test puts on.
final class FakeMusicPlayer: ObservableObject, MusicPlayerProtocol {
    let name: MusicPlayerName? = .appleMusic
    @Published var currentTrack: MusicTrack?
    @Published var playbackState: PlaybackState = .paused(time: 0)

    init(track: MusicTrack?) {
        currentTrack = track
    }

    var currentTrackWillChange: AnyPublisher<MusicTrack?, Never> {
        $currentTrack.eraseToAnyPublisher()
    }

    var playbackStateWillChange: AnyPublisher<PlaybackState, Never> {
        $playbackState.eraseToAnyPublisher()
    }

    var playbackTime: TimeInterval {
        get { playbackState.time }
        set { playbackState = .paused(time: newValue) }
    }

    func resume() {}
    func pause() {}
    func skipToNextItem() {}
    func skipToPreviousItem() {}
    func updatePlayerState() {}
}

/// Stands in for the scripting object Music gives for "the current track":
/// every read and write goes to whatever plays at that moment.
final class FakeCurrentTrackReference: NSObject {
    var playingSong: FakeMusicSong
    /// The song Music moves on to right after its lyrics are next read.
    var songAfterNextRead: FakeMusicSong?

    init(playingSong: FakeMusicSong) {
        self.playingSong = playingSong
    }

    @objc var persistentID: String {
        playingSong.persistentID
    }

    @objc var lyrics: String {
        get {
            defer { moveOnIfDue() }
            return playingSong.lyrics
        }
        set { playingSong.lyrics = newValue }
    }

    func moveOnIfDue() {
        guard let songAfterNextRead else { return }
        playingSong = songAfterNextRead
        self.songAfterNextRead = nil
    }
}
