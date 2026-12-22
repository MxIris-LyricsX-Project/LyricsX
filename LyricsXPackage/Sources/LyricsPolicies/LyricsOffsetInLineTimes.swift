import Foundation
import LyricsKit

extension Lyrics {
    /// A copy for writing to a source other players read, many of which ignore
    /// an `[offset:]` tag: the offset is moved into every line time and the tag
    /// is left out. Word timings count from their line's start, so they move
    /// with it. A line the offset would put before the start of the track is
    /// put at zero.
    ///
    /// `nil` when that would put two different line times at zero. LyricsKit
    /// attaches translations and word timings by time, so the lines that met
    /// there would swap or lose them, and nothing could tell their times apart
    /// again; the caller writes the lyrics with their tag instead.
    ///
    /// The lyrics on screen keep their own times, which the panel and saved
    /// translations use to recognise a line, so only what is written changes.
    public var withOffsetInLineTimes: Lyrics? {
        var idTags = idTags
        idTags[.offset] = nil
        guard offset != 0 else {
            return Lyrics(lines: lines, idTags: idTags, metadata: metadata)
        }
        let shift = TimeInterval(offset) / 1000
        var shiftedLines = lines
        var originalTimeAtZero: Int?
        for index in shiftedLines.indices {
            let originalPosition = shiftedLines[index].position
            let shiftedPosition = max(0, originalPosition - shift)
            // Compared as written, in whole milliseconds.
            if Self.milliseconds(shiftedPosition) == 0 {
                let originalTime = Self.milliseconds(originalPosition)
                if let originalTimeAtZero, originalTimeAtZero != originalTime {
                    return nil
                }
                originalTimeAtZero = originalTime
            }
            shiftedLines[index].position = shiftedPosition
        }
        return Lyrics(lines: shiftedLines, idTags: idTags, metadata: metadata)
    }

    private static func milliseconds(_ position: TimeInterval) -> Int {
        Int((position * 1000).rounded())
    }
}
