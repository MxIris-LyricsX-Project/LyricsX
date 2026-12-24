import Foundation

extension LyricsPreviewDocument {
    /// Throws when the file cannot be read, is far larger than lyrics ever are,
    /// or its text encoding is unknown.
    public init(contentsOf fileURL: URL) throws {
        if let fileSize = try fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize, fileSize > Self.maximumFileSize {
            throw CocoaError(.fileReadTooLarge)
        }
        try self.init(
            lyricsText: Self.text(of: Data(contentsOf: fileURL)),
            fallbackTitle: Self.displayName(of: fileURL)
        )
    }

    /// In bytes. The largest file in a library of 2,200 songs, with word timing,
    /// has 230,000. Whatever is far beyond that is not lyrics, and laying it out
    /// would only keep Quick Look waiting.
    private static let maximumFileSize = 1_000_000

    /// The file's name as the Finder shows it, without its extension. The two
    /// differ where a name has a slash, which the file system keeps as a colon.
    private static func displayName(of fileURL: URL) -> String {
        let displayName = FileManager.default.displayName(atPath: fileURL.path(percentEncoded: false))
        let fileExtension = "." + fileURL.pathExtension
        return displayName.hasSuffix(fileExtension) ? String(displayName.dropLast(fileExtension.count)) : displayName
    }

    /// LyricsX writes UTF-8. An `.lrc` from elsewhere, which has the same type,
    /// is often in one of the older East Asian encodings.
    private static func text(of data: Data) throws -> String {
        if let text = String(data: data, encoding: .utf8) {
            return text
        }
        var convertedText: NSString?
        // Judged by the text and not by the encoding returned, which can name
        // one even when nothing was converted.
        _ = NSString.stringEncoding(
            for: data,
            encodingOptions: [
                .suggestedEncodingsKey: olderEncodings.map(\.rawValue),
                .useOnlySuggestedEncodingsKey: true,
                .allowLossyKey: false,
            ],
            convertedString: &convertedText,
            usedLossyConversion: nil
        )
        guard let convertedText else {
            throw CocoaError(.fileReadUnknownStringEncoding)
        }
        return convertedText as String
    }

    private static let olderEncodings: [String.Encoding] = [
        .utf16,
        String.Encoding(coreFoundationEncoding: .GB_18030_2000),
        String.Encoding(coreFoundationEncoding: .big5),
        .shiftJIS,
        String.Encoding(coreFoundationEncoding: .EUC_KR),
    ]
}

extension String.Encoding {
    fileprivate init(coreFoundationEncoding: CFStringEncodings) {
        self.init(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(coreFoundationEncoding.rawValue)))
    }
}
