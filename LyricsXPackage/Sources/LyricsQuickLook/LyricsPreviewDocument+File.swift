import Foundation

extension LyricsPreviewDocument {
    /// Throws when the file cannot be read or its text encoding is unknown.
    public init(contentsOf fileURL: URL) throws {
        try self.init(
            lyricsText: String(contentsOf: fileURL, encoding: .utf8),
            fallbackTitle: fileURL.deletingPathExtension().lastPathComponent
        )
    }
}
