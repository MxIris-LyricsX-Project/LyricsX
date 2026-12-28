import Dependencies
import Foundation
import LyricsFoundation
import LyricsUtilities
import MusicPlayer

/// One export of the lyrics on screen beside the playing track: what the file
/// is to hold, as the lyrics were when the export was asked for, and the file
/// beside their track. It stays right whatever plays, shows or changes by the
/// time it is written.
public struct LyricsBesideTrackExportRequest {
    public let plan: LyricsBesideTrackExport.Plan
    fileprivate let content: String
}

/// How preparing an export ended.
public enum LyricsBesideTrackExportPreparation {
    case ready(LyricsBesideTrackExportRequest)
    /// The playing track has no file on this Mac — a Music stream.
    case trackHasNoFile
    /// No track is playing, or it has no lyrics on screen.
    case nothingToExport
}

/// The status menu's "Export as .lrc/.lrcx Beside Track"
/// (`LyricsBesideTrackExport`): an export only, which leaves the hand picks,
/// the lyrics on screen and their file as they were. The coordinator pairs
/// the lyrics with their track; `LyricsFileExporter` formats and writes.
extension LyricsPlaybackCoordinator {
    /// The players that say which file is playing.
    private static let playersReportingTrackFile: [MusicPlayerName] = [.appleMusic, .vox]

    /// Whether the menu items are enabled: there are lyrics on screen and the
    /// player can say which file is playing. Asks nothing over Apple Events,
    /// so it is safe on the main thread; a track without a file — a Music
    /// stream — is only found out by `prepareLyricsBesideTrackExport`.
    public var canExportLyricsBesideTrack: Bool {
        let playerName = selectedPlayer.name
        return currentLyrics != nil && Self.playersReportingTrackFile.contains { $0 == playerName }
    }

    /// Prepares exporting the lyrics on screen in `format` for the playing
    /// track, and hands the result to `completion` on the main thread.
    ///
    /// The track and the lyrics' text are taken now, as a pair; the track's file is read
    /// on the Music scripting queue, since that blocks on the player, and is
    /// the track's own even if the player moves on meanwhile
    /// (`MusicLyricsWriter.localFileURL(of:)`).
    public func prepareLyricsBesideTrackExport(
        format: LyricsBesideTrackExport.Format,
        completion: @escaping (LyricsBesideTrackExportPreparation) -> Void
    ) {
        guard let track = selectedPlayer.currentTrack,
              let content = contentOnScreen(as: format, for: track) else {
            completion(.nothingToExport)
            return
        }
        musicWriter.scriptingQueue.async { [musicWriter] in
            let preparation: LyricsBesideTrackExportPreparation
            if let trackFileURL = musicWriter.localFileURL(of: track) {
                let plan = LyricsBesideTrackExport.plan(
                    format: format,
                    trackFileURL: trackFileURL,
                    existingFile: { FileManager.default.fileExists(atPath: $0.path) }
                )
                preparation = .ready(LyricsBesideTrackExportRequest(plan: plan, content: content))
            } else {
                preparation = .trackHasNoFile
            }
            DispatchQueue.main.async {
                completion(preparation)
            }
        }
    }

    /// What a file in `format` holds for the lyrics on screen, if they are
    /// `track`'s, which the caller has just read from the player. Formatted on
    /// the lyrics display queue, where lyrics are changed.
    ///
    /// The player announces a new track before it reports it, and that queue
    /// then clears the old one's lyrics. So lyrics read there after `track`
    /// are not an earlier track's, and with `track` still playing they are not
    /// a later one's either.
    private func contentOnScreen(as format: LyricsBesideTrackExport.Format, for track: MusicTrack) -> String? {
        @Dependency(\.lyricsAppEnvironment) var environment
        return performOnLyricsDisplayQueue {
            guard let lyrics = currentLyrics, selectedPlayer.currentTrack?.id == track.id else {
                return nil
            }
            return LyricsFileExporter.content(
                of: lyrics,
                as: format,
                convertChineseText: environment.convertChineseText
            )
        }
    }

    /// Writes `request` to its file and calls `completion` on the main thread.
    /// Off the lyrics display queue: a slow external or network drive must not
    /// hold up the lyrics on screen.
    ///
    /// `replacingExistingFile` says the user agreed to replace the file the
    /// request found; without it a file that has turned up since is not
    /// replaced, and the export fails (`LyricsFileExporter.write`).
    public func exportLyricsBesideTrack(
        _ request: LyricsBesideTrackExportRequest,
        replacingExistingFile: Bool,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result<Void, Error> {
                try LyricsFileExporter.write(
                    request.content,
                    to: request.plan.fileURL,
                    replacingExistingFile: replacingExistingFile
                )
            }
            if case .failure(let error) = result {
                log(error.localizedDescription)
            }
            DispatchQueue.main.async {
                completion(result)
            }
        }
    }
}
