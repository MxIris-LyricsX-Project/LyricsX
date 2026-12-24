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
        guard let lyrics = Lyrics(lyricsText) else {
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
                text: line.content.trimmingCharacters(in: .whitespacesAndNewlines),
                translation: line.attachments
                    .translation(languageCodeCandidate: translationLanguages)?
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .nonEmpty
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

    /// Nil for a time no clock could show: the file can say anything.
    private static func timestamp(for position: TimeInterval) -> String? {
        guard let seconds = Int(exactly: position.rounded(.down)) else { return nil }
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
