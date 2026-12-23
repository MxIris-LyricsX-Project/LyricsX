/// Times given to single words inside a line, counted from the start of the
/// track: enhanced LRC's `[00:10.00]<00:10.00>Two <00:10.40>words`, or the same
/// with square brackets.
///
/// LyricsKit has no use for them and reads them as part of the text, unlike its
/// own word timings, which count from the start of their line. So moving a line
/// leaves them behind and pulls the words off their beat in the players that do
/// read them. Lyrics that have any keep their times.
enum AbsoluteWordTimes {
    // Swift Regex is not Sendable because a custom matching component can
    // capture mutable state. This literal contains no custom components.
    private nonisolated(unsafe) static let tag = #/[\[<][0-9]+:[0-9]+(?:\.[0-9]+)?[\]>]/#
        .matchingSemantics(.unicodeScalar)

    /// - Parameter text: A line without the time tags it starts with.
    static func appear(in text: Substring) -> Bool {
        text.firstMatch(of: tag) != nil
    }
}
