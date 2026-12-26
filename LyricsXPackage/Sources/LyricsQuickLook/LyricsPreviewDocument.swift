import Foundation
import LyricsKit
import LyricsTranslation

/// What the Quick Look preview of a lyrics file shows.
public struct LyricsPreviewDocument: Equatable, Sendable {
    public struct Line: Equatable, Sendable {
        /// "mm:ss", or nil for text without time tags.
        public var timestamp: String?
        /// Empty for a gap between verses.
        public var text: String
        public var translation: String?

        public init(timestamp: String? = nil, text: String, translation: String? = nil) {
            self.timestamp = timestamp
            self.text = text
            self.translation = translation
        }
    }

    public var title: String
    public var artist: String?
    public var album: String?
    public var lines: [Line]

    public init(title: String, artist: String? = nil, album: String? = nil, lines: [Line]) {
        self.title = title
        self.artist = artist
        self.album = album
        self.lines = lines
    }

    /// `fallbackTitle` is shown when the lyrics carry no title tag. Text without
    /// a single timed line is shown as it is, under `fallbackTitle`.
    public init(lyricsText: String, fallbackTitle: String) {
        guard let lyrics = Lyrics(Self.readingTimesInOtherDigits(in: lyricsText)) else {
            let lines = lyricsText
                .split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
                .map { Line(text: $0.trimmingCharacters(in: .whitespaces)) }
            self.init(title: fallbackTitle, lines: Self.collapsingGaps(in: lines))
            return
        }

        // The translation the app shows while no display language is set, and
        // on the lines without it, one that names no language.
        let translationLanguages = [lyrics.bestCoveringTranslationLanguage(), nil]
        let lines = lyrics.lines.map { line in
            Line(
                timestamp: Self.timestamp(for: line.position),
                text: Self.removingWordTimes(from: line.content).trimmingCharacters(in: .whitespacesAndNewlines),
                translation: translationLanguages.lazy.compactMap { language in
                    line.attachments
                        .translation(languageCodeCandidate: [language])?
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                        .nonEmpty
                }.first
            )
        }
        self.init(
            title: lyrics.idTags[.title] ?? fallbackTitle,
            artist: lyrics.idTags[.artist],
            album: lyrics.idTags[.album],
            lines: Self.collapsingGaps(in: lines)
        )
    }

    /// `lines` with each run of gaps made one, and none at either end.
    private static func collapsingGaps(in lines: [Line]) -> [Line] {
        var result: [Line] = []
        for line in lines where !line.isGap || result.last?.isGap == false {
            result.append(line)
        }
        if result.last?.isGap == true {
            result.removeLast()
        }
        return result
    }

    /// `text` with the time tags its lines start with in ASCII digits.
    ///
    /// LyricsKit takes a numeral of any script for a digit when it looks for
    /// time tags, and traps when it then reads one that is not ASCII. That ends
    /// the extension's process, and any file may be previewed. A tag holding
    /// numerals that are no digits (`[一:二]`) is no time, and goes.
    private static func readingTimesInOtherDigits(in text: String) -> String {
        let timeTag = #/\[[-+]?\d+:\d+(?:\.\d+)?\]/#.matchingSemantics(.unicodeScalar)
        let leadingTimeTags = #/^(?:\[[-+]?\d+:\d+(?:\.\d+)?\])+/#
            .anchorsMatchLineEndings()
            .matchingSemantics(.unicodeScalar)
        return text.replacing(leadingTimeTags) { match in
            match.output.replacing(timeTag) { inASCIIDigits($0.output) ?? "" }
        }
    }

    /// Nil when `timeTag` holds a numeral that is not a decimal digit.
    private static func inASCIIDigits(_ timeTag: Substring) -> String? {
        var result = ""
        for scalar in timeTag.unicodeScalars {
            if scalar.isASCII {
                result.unicodeScalars.append(scalar)
            } else if scalar.properties.numericType == .decimal, let digit = scalar.properties.numericValue {
                result += String(Int(digit))
            } else {
                return nil
            }
        }
        return result
    }

    /// `text` without the times enhanced LRC gives to single words,
    /// `<00:10.00>Two <00:10.40>words`, which LyricsKit reads as text. They
    /// come in square brackets too.
    ///
    /// Stricter than `AbsoluteWordTimes` in LyricsPolicies, which only asks
    /// whether a line has any: what is taken for a time here is gone from the
    /// lyrics, so `[3:16]`, without a fraction, stays.
    private static func removingWordTimes(from text: String) -> String {
        text.replacing(#/<[0-9]+:[0-9]+\.[0-9]+>|\[[0-9]+:[0-9]+\.[0-9]+\]/#.matchingSemantics(.unicodeScalar), with: "")
    }

    /// Nil for a time no clock could show: the file can say anything.
    private static func timestamp(for position: TimeInterval) -> String? {
        guard position >= 0, let seconds = Int(exactly: position.rounded(.down)) else { return nil }
        return String(format: "%02ld:%02ld", seconds / 60, seconds % 60)
    }
}

extension LyricsPreviewDocument.Line {
    /// Nothing to read on the line: a gap between verses.
    var isGap: Bool {
        text.isEmpty && translation == nil
    }
}

extension String {
    fileprivate var nonEmpty: String? {
        isEmpty ? nil : self
    }
}
