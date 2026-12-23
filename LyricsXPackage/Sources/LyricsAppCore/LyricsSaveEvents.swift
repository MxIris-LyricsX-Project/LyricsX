import Combine
import Foundation
import LyricsFoundation

/// Announces every lyrics file `Lyrics.persist()` writes.
///
/// Ten places call `persist()`, and whichever of them wrote the source the
/// lyrics came from, the offset kept for it (`TrackLyricsOffsets`) is done
/// waiting. An event keeps `persist()` from having to know who is listening.
public enum LyricsSaveEvents {
    public struct Save {
        public let lyrics: Lyrics
        public let fileURL: URL
        /// The text now in the file. Its line times can hold the offset that
        /// `lyrics` still carry apart from theirs.
        public let contents: String
    }

    /// Sent on `DispatchQueue.lyricsDisplay`, before `persist()` returns, and
    /// only after a write that succeeded.
    public static let didSave = PassthroughSubject<Save, Never>()
}
