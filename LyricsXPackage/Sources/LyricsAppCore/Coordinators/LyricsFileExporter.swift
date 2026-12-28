import Foundation
import LyricsFoundation

/// Writes lyrics into a file for other players to read. An export, not a save:
/// it only reads the lyrics, so their file, `needsPersist` and the save
/// announcement (`LyricsSaveEvents`) are left to `persist()`.
enum LyricsFileExporter {
    /// What a file in `format` holds for `lyrics`.
    ///
    /// Both formats carry the offset in their line times where they can, as
    /// every file LyricsX writes beside a track does: other players read it,
    /// and many ignore an `[offset:]` tag. The `.lrc` is the plain LRC text
    /// "Write to iTunes" puts into Music in its plain-LRC mode — one line per
    /// time tag, with at most one translation after it in 【】, no word
    /// timing, Chinese-converted; the `.lrcx` keeps every translation, word
    /// timing and the source text, as every saved `.lrcx` does.
    static func content(
        of lyrics: Lyrics,
        as format: LyricsBesideTrackExport.Format,
        convertChineseText: (String) -> String
    ) -> String {
        switch format {
        case .lrc:
            return MusicLyricsWriter.formattedMusicLyricsContent(
                for: lyrics,
                convertToPlainLRC: true,
                // Not read for plain LRC, whose 【】 translation is always there.
                includeTranslation: true,
                convertChineseText: convertChineseText
            )
        case .lrcx:
            return (lyrics.withOffsetInLineTimes ?? lyrics).description
        }
    }

    /// Writes `content` to `fileURL`.
    ///
    /// With `replacingExistingFile` — the user agreed to replace the file
    /// found there — an existing file is replaced. Without it the write fails
    /// if a file has turned up since that was checked, instead of replacing
    /// one nobody agreed to replace.
    static func write(_ content: String, to fileURL: URL, replacingExistingFile: Bool) throws {
        let data = Data(content.utf8)
        if replacingExistingFile {
            try data.write(to: fileURL, options: .atomic)
        } else {
            try writeNewFile(data, to: fileURL)
        }
    }

    /// Writes a finished file into place in one step, refusing to replace one.
    ///
    /// `FileManager.moveItem` is no such step: it looks for a file first and
    /// renames after, so one that turns up in between is replaced.
    private static func writeNewFile(_ data: Data, to fileURL: URL) throws {
        let temporaryURL = fileURL.deletingLastPathComponent()
            .appendingPathComponent(".\(UUID().uuidString).tmp")
        defer {
            // Gone already once it was renamed.
            try? FileManager.default.removeItem(at: temporaryURL)
        }
        try data.write(to: temporaryURL, options: .withoutOverwriting)
        if renamex_np(temporaryURL.path, fileURL.path, UInt32(RENAME_EXCL)) == 0 {
            return
        }
        switch errno {
        case EEXIST:
            throw CocoaError(.fileWriteFileExists, userInfo: [NSFilePathErrorKey: fileURL.path])
        case ENOTSUP:
            // exFAT, common on external drives, has no such rename. Creating
            // the file in place still never replaces one, though a write that
            // fails part-way can leave an incomplete file.
            try data.write(to: fileURL, options: .withoutOverwriting)
        case let code:
            throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
        }
    }
}
