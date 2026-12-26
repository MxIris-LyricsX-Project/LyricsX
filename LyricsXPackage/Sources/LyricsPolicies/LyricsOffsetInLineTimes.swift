import Foundation
import LyricsKit

extension Lyrics {
    /// A copy for writing to a source other players read, many of which ignore
    /// an `[offset:]` tag: the offset is moved into every line time and the tag
    /// is left out. Word timings count from their line's start, so they move
    /// with it. A line the offset would put before the start of the track is
    /// put at zero.
    ///
    /// `nil` when the lyrics cannot be moved whole, and the caller writes them
    /// with their tag instead:
    /// - Two different line times would meet at zero. LyricsKit attaches
    ///   translations and word timings by time, so the lines that met there
    ///   would swap or lose them, and nothing could tell their times apart again.
    /// - Words have times of their own (`AbsoluteWordTimes`), which would stay
    ///   behind.
    /// - A time or the offset is a number no real lyrics have.
    ///
    /// The lyrics on screen keep their own times, which the panel and saved
    /// translations use to recognise a line, so only what is written changes.
    public var withOffsetInLineTimes: Lyrics? {
        var idTags = idTags
        idTags[.offset] = nil
        guard offset != 0 else {
            return Lyrics(lines: lines, idTags: idTags, metadata: metadata)
        }
        var shiftedLines = lines
        var originalTimeAtZero: Int?
        for index in shiftedLines.indices {
            guard !AbsoluteWordTimes.appear(in: shiftedLines[index].content[...]) else {
                return nil
            }
            // In whole milliseconds, as times are written. In seconds, 64.1
            // less 4.1 falls a hair short of 60 and prints as "00:60.000".
            guard let originalTime = Int(exactly: (shiftedLines[index].position * 1000).rounded()) else {
                return nil
            }
            let (difference, overflow) = originalTime.subtractingReportingOverflow(offset)
            guard !overflow else {
                return nil
            }
            let shiftedTime = max(0, difference)
            if shiftedTime == 0 {
                if let originalTimeAtZero, originalTimeAtZero != originalTime {
                    return nil
                }
                originalTimeAtZero = originalTime
            }
            shiftedLines[index].position = TimeInterval(shiftedTime) / 1000
        }
        return Lyrics(lines: shiftedLines, idTags: idTags, metadata: metadata)
    }
}
