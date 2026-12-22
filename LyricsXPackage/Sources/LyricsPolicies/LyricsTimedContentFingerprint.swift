import Foundation
import LyricsKit

extension Lyrics {
    /// Identifies lyrics by line timestamps and text. Providers can return the
    /// same timed words with different tags or attachments, so only the timed
    /// text determines whether two candidates represent the same lyrics.
    /// The candidate pool and translation key use this identity. Stored track
    /// offsets (`TrackLyricsOffsets`) hash it, so changing its format forgets them.
    public var timedContentFingerprint: String {
        lines.map { "\($0.position)|\($0.content)" }.joined(separator: "\n")
    }

    /// Whether the same words show at the same moments: each side's times less
    /// its own offset, never before zero. Lyrics read again after a save moved
    /// their offset into the line times differ from the first reading in every
    /// time, but not in this.
    public func showsTheSame(as other: Lyrics) -> Bool {
        lines.count == other.lines.count && zip(lines, other.lines).allSatisfy { line, otherLine in
            line.content == otherLine.content
                && abs(max(0, line.position - timeDelay) - max(0, otherLine.position - other.timeDelay)) < 0.000_5
        }
    }
}
