import Foundation

/// The status menu's "Export as .lrc/.lrcx Beside Track": writing the lyrics
/// on screen into a file beside the playing track.
///
/// Exporting is an explicit action, so — like "Write to iTunes", which
/// replaces whatever Music holds — it is not gated on "Allow writing changes
/// back to lyrics beside the track", which covers the writes LyricsX makes on
/// its own. Which players can export is the coordinator's business
/// (`LyricsPlaybackCoordinator.canExportLyricsBesideTrack`).
///
/// It is only an export: the hand picks, the lyrics on screen and their file
/// stay as they were. What the next play loads follows the usual order — a
/// hand pick, the embedded lyrics, the `.lrcx` and `.lrc` beside the track
/// (with "Load lyrics from music file" on), then the library — which may
/// reach the exported file like any other file beside the track.
public enum LyricsBesideTrackExport {
    public enum Format: Sendable {
        /// Plain LRC: one line per time tag, with at most one translation after
        /// it in 【】 and no word timing.
        case lrc
        /// LyricsX's own format, with everything the lyrics carry.
        case lrcx

        public var pathExtension: String {
            switch self {
            case .lrc: return "lrc"
            case .lrcx: return "lrcx"
            }
        }
    }

    public struct Plan: Equatable, Sendable {
        public let format: Format
        public let fileURL: URL
        /// A file of that name is beside the track already and is replaced,
        /// which the user confirms first.
        public let replacesExistingFile: Bool
    }

    /// The file an export in `format` writes for `trackFileURL`.
    /// `existingFile` says whether a file is already at a URL.
    public static func plan(
        format: Format,
        trackFileURL: URL,
        existingFile: (URL) -> Bool
    ) -> Plan {
        let fileURL = trackFileURL
            .deletingPathExtension()
            .appendingPathExtension(format.pathExtension)
        return Plan(format: format, fileURL: fileURL, replacesExistingFile: existingFile(fileURL))
    }
}
