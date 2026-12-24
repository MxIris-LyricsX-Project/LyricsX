import Foundation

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

    /// `fallbackTitle` is shown when the lyrics carry no title tag.
    public init(lyricsText: String, fallbackTitle: String) {
        self.init(title: fallbackTitle, lines: lyricsText.split(whereSeparator: \.isNewline).map { Line(text: String($0)) })
    }
}
