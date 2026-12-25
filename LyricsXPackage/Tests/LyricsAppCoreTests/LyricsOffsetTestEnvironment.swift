import Dependencies
import Foundation
import LyricsAppCore
import LyricsFoundation
import LyricsSettings
import LyricsUtilities
import MusicPlayer
import Testing

/// A song on disk with a lyrics library and preferences of its own, all in a
/// temporary folder: nothing here reads or writes the user's `~/Music/LyricsX`.
final class LyricsOffsetTestEnvironment {
    let songFolderURL: URL
    let libraryFolderURL: URL
    let userDefaults: UserDefaults
    private let rootURL: URL
    private let suiteName: String

    init() throws {
        self.rootURL = FileManager.default.temporaryDirectory
            .appending(path: "LyricsOffsetTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        // Saves are announced to every coordinator in the process, and a file is
        // known by its name and folder: tests running side by side need folders
        // of their own names, or one's save clears another's offsets.
        let environmentIdentifier = UUID().uuidString
        self.songFolderURL = rootURL.appending(path: "Songs-\(environmentIdentifier)", directoryHint: .isDirectory)
        self.libraryFolderURL = rootURL.appending(path: "Library-\(environmentIdentifier)", directoryHint: .isDirectory)
        for folderURL in [songFolderURL, libraryFolderURL] {
            try FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)
        }
        self.suiteName = "LyricsOffsetTests.\(UUID().uuidString)"
        self.userDefaults = try #require(UserDefaults(suiteName: suiteName))
    }

    deinit {
        userDefaults.removePersistentDomain(forName: suiteName)
        try? FileManager.default.removeItem(at: rootURL)
    }

    var songURL: URL {
        songFolderURL.appending(path: "Song.m4a")
    }

    var besideTrackURL: URL {
        songFolderURL.appending(path: "Song.lrcx")
    }

    /// Where LyricsX saves the lyrics of `track()` in this environment's library.
    var libraryFileURL: URL {
        libraryFolderURL.appending(path: "Song - Artist.lrcx")
    }

    /// Runs `operation` with the library in this environment's folder.
    func withSettings<Result>(
        writesBackBesideTrack: Bool = false,
        writesBackToMusic: Bool = false,
        _ operation: () throws -> Result
    ) throws -> Result {
        var snapshot = SettingsSnapshot()
        try LyricsSavingLocationOptions.chooseOtherFolder(libraryFolderURL, in: &snapshot.general)
        snapshot.general.loadLyricsBesideTrack = true
        snapshot.general.writeBackToLyricsBesideTrack = writesBackBesideTrack
        snapshot.general.writeBackOffsetsToEmbeddedLyrics = writesBackToMusic
        return try withDependencies {
            $0.settingsSnapshot = SettingsSnapshotReader(snapshot)
        } operation: {
            try operation()
        }
    }

    func track(embeddedIn song: FakeMusicSong? = nil) -> MusicTrack {
        MusicTrack(
            id: "TRACK",
            title: "Song",
            album: nil,
            artist: "Artist",
            fileURL: songURL,
            originalTrack: song
        )
    }

    private var library: LyricsLibraryRepository {
        LyricsLibraryRepository(
            scriptingQueue: DispatchQueue(label: "LyricsOffsetTests"),
            userDefaults: userDefaults,
            musicIsPlaying: { _ in true }
        )
    }

    /// What the automatic lookup finds for `track`, read from disk or Music anew.
    func load(_ track: MusicTrack) throws -> LoadedLocalLyrics {
        try performOnLyricsDisplayQueue {
            try #require(library.automaticLocalLookup(for: track, title: "Song", artist: "Artist")).loaded
        }
    }

    /// What the Local Lyrics menu offers for `track` from `source`, read anew
    /// as it is each time the menu opens.
    func choose(_ source: LocalLyricsSource, for track: MusicTrack) throws -> LoadedLocalLyrics {
        try performOnLyricsDisplayQueue {
            try #require(library.localLyricsChoices(for: track).first { $0.source == source }).loaded
        }
    }
}

/// Stands in for the scripting object of a song in Music.
final class FakeMusicSong: NSObject {
    @objc dynamic var lyrics: String
    @objc let persistentID: String

    init(lyrics: String, persistentID: String = "TRACK") {
        self.lyrics = lyrics
        self.persistentID = persistentID
    }
}
