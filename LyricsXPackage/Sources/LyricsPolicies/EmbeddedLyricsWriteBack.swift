import Foundation

/// Writes an offset back to the lyrics embedded in a Music track. Exporting
/// the lyrics on screen would apply the user's display preferences and lose
/// word timings, so the adjustment works directly on the text Music supplied.
public enum EmbeddedLyricsWriteBack {
    // Swift Regex is not Sendable because a custom matching component can
    // capture mutable state. These two literals contain no custom components.
    // One Unicode scalar at a time, as LyricsKit reads lyrics: by characters, a
    // tag that a combining mark follows would not be found.
    private nonisolated(unsafe) static let timeTag = #/\[([+-]?[0-9]+):([0-9]+(?:\.[0-9]+)?)\]/#
        .matchingSemantics(.unicodeScalar)
    private nonisolated(unsafe) static let offsetTag = #/\[\h*offset\h*:\h*[+-]?[0-9]+\h*\]/#
        .matchingSemantics(.unicodeScalar)

    /// Returns the text Music stored if the write could be verified. Music
    /// reads and writes the field in separate calls, so prepare the new text
    /// before checking that the original is still there.
    public static func write(
        original: String,
        offset: Int,
        read: () -> String?,
        replace: (String) -> Void
    ) -> String? {
        guard let content = shiftedContent(original, offset: offset),
              let current = read(),
              current.utf8.elementsEqual(original.utf8) else {
            return nil
        }
        replace(content)
        // Music may normalize line endings when it saves the field.
        guard let stored = read(),
              LyricsStoragePolicy.comparableLines(of: stored) == LyricsStoragePolicy.comparableLines(of: content) else {
            return nil
        }
        return stored
    }

    /// Moves the time tags at the start of each line, including those on
    /// translation and word timing lines. The displayed offset already includes
    /// the source's `[offset:]` value, so leaving the tag in place would apply
    /// that part of the adjustment twice.
    ///
    /// `nil` when the lyrics cannot be moved whole: no line has a time, words
    /// have times of their own, or two lines would meet at zero.
    static func shiftedContent(_ original: String, offset: Int) -> String? {
        var remaining = original[...]
        var result = ""
        var foundTime = false
        var originalTimeAtZero: TimeInterval?
        while !remaining.isEmpty {
            let end = remaining.firstIndex(where: \.isNewline) ?? remaining.endIndex
            var line = remaining[..<end]
            let next = end == remaining.endIndex ? end : remaining.index(after: end)
            let ending = remaining[end..<next]
            remaining = remaining[next...]
            if line.wholeMatch(of: offsetTag) != nil {
                continue
            }

            while let match = line.prefixMatch(of: timeTag) {
                guard let minutes = Double(match.1),
                      let seconds = Double(match.2) else {
                    return nil
                }
                let originalTime = minutes * 60 + seconds
                guard let time = Int(exactly: (originalTime * 1000).rounded()) else {
                    return nil
                }
                let (shifted, overflow) = time.subtractingReportingOverflow(offset)
                guard !overflow else {
                    return nil
                }
                let milliseconds = max(0, shifted)
                // Credits and attachments can already share a time. Only a new
                // collision at zero would merge previously distinct positions.
                if milliseconds == 0 {
                    if let originalTimeAtZero, originalTimeAtZero != originalTime {
                        return nil
                    }
                    originalTimeAtZero = originalTime
                }
                result += String(
                    format: "[%02lld:%02lld.%03lld]",
                    milliseconds / 60000,
                    milliseconds / 1000 % 60,
                    milliseconds % 1000
                )
                line = line[match.range.upperBound...]
                foundTime = true
            }
            guard !AbsoluteWordTimes.appear(in: line) else {
                return nil
            }
            result += line
            result += ending
        }
        return foundTime ? result : nil
    }
}
