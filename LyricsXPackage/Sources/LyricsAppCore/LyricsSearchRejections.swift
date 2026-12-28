import Foundation
import LyricsUtilities
import MusicPlayer

/// The tracks and albums the user told LyricsX not to search lyrics for, with
/// "Wrong Lyrics" and "Do Not Search Lyrics for This Album".
///
/// While a track is listed here its next play stops before any lookup, the
/// lyrics picked for it by hand included, so a hand pick has to lift the
/// rejection. Earlier versions listed a track again each time the shortcut
/// was pressed, and those lists are still in the preferences: lifting a
/// rejection removes every entry.
public struct LyricsSearchRejections {
    private let userDefaults: UserDefaults

    public init(userDefaults: UserDefaults = defaults) {
        self.userDefaults = userDefaults
    }

    public func containsTrack(_ track: MusicTrack) -> Bool {
        userDefaults[.noSearchingTrackIds].contains(where: identifiers(of: track).contains)
    }

    public func containsAlbum(of track: MusicTrack) -> Bool {
        guard let album = track.album else { return false }
        return userDefaults[.noSearchingAlbumNames].contains(album)
    }

    public func rejectTrack(_ track: MusicTrack) {
        guard !containsTrack(track) else { return }
        userDefaults[.noSearchingTrackIds].append(track.id)
    }

    public func rejectAlbum(of track: MusicTrack) {
        guard let album = track.album, !containsAlbum(of: track) else { return }
        userDefaults[.noSearchingAlbumNames].append(album)
    }

    public func liftTrack(_ track: MusicTrack) {
        guard containsTrack(track) else { return }
        userDefaults[.noSearchingTrackIds].removeAll(where: identifiers(of: track).contains)
    }

    public func liftAlbum(of track: MusicTrack) {
        guard let album = track.album, containsAlbum(of: track) else { return }
        userDefaults[.noSearchingAlbumNames].removeAll { $0 == album }
    }

    /// What `track` may be listed under. An entry made up to 1.12.0 doesn't say
    /// which artist's song it is for, so it goes on rejecting every song it
    /// did, until one of them is lifted.
    private func identifiers(of track: MusicTrack) -> [String] {
        [track.id, track.identifierWithoutArtist].compactMap { $0 }
    }
}
