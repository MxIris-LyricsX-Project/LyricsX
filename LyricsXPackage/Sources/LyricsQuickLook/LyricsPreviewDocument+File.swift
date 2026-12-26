import Foundation

extension LyricsPreviewDocument {
    /// Throws when the file cannot be read, is far larger than lyrics ever are,
    /// or its text encoding is unknown.
    public init(contentsOf fileURL: URL) throws {
        // A link has a size of its own; what counts is the file behind it.
        let fileSize = try fileURL.resolvingSymlinksInPath().resourceValues(forKeys: [.fileSizeKey]).fileSize
        if let fileSize, fileSize > Self.maximumFileSize {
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
    /// is often in an older encoding.
    private static func text(of data: Data) throws -> String {
        if let text = String(data: data, encoding: .utf8) ?? damagedUTF8Text(of: data) {
            return text
        }
        // With the Western European encoding to choose from, the system finds
        // none for a few East Asian files that it reads without it.
        if let text = text(of: data, inOneOf: eastAsianEncodings + [.windowsCP1252]) ?? text(of: data, inOneOf: eastAsianEncodings) {
            return text
        }
        throw CocoaError(.fileReadUnknownStringEncoding)
    }

    /// `data` read as UTF-8, each damaged character as U+FFFD; nil when it looks
    /// like another encoding. A download cut off inside a character is no longer
    /// UTF-8, and the system would read all of it as something else.
    ///
    /// Text in another encoding hardly ever forms a UTF-8 character by accident,
    /// so it has more damage than characters beyond ASCII.
    private static func damagedUTF8Text(of data: Data) -> String? {
        let text = String(decoding: data, as: UTF8.self)
        var damagedCount = 0
        var intactCount = 0
        for scalar in text.unicodeScalars where !scalar.isASCII {
            if scalar == "\u{FFFD}" {
                damagedCount += 1
            } else {
                intactCount += 1
            }
        }
        return damagedCount < intactCount ? text : nil
    }

    /// Nil when the system finds `data` to be in none of `encodings`. Judged by
    /// the text and not by the encoding returned, which can name one even when
    /// nothing was converted.
    private static func text(of data: Data, inOneOf encodings: [String.Encoding]) -> String? {
        var convertedText: NSString?
        _ = NSString.stringEncoding(
            for: data,
            encodingOptions: [
                .suggestedEncodingsKey: encodings.map(\.rawValue),
                .useOnlySuggestedEncodingsKey: true,
                .allowLossyKey: false,
            ],
            convertedString: &convertedText,
            usedLossyConversion: nil
        )
        return convertedText as String?
    }

    /// UTF-16 with them: it only shows up with a byte order mark.
    private static let eastAsianEncodings: [String.Encoding] = [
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
