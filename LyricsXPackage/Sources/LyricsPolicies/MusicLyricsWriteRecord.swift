import Foundation

/// Remembers, per track, what LyricsX wrote into the lyrics field of Music,
/// so that automatic writing can tell its own text from lyrics the user put
/// there.
///
/// Automatic writing used to overwrite the field after every search. LyricsX
/// cannot read plain-text lyrics, so it searches past them, and the first
/// lyrics it found replaced the user's own for good. Now it writes only into
/// an empty field, or over text this record says LyricsX wrote there and
/// nobody has edited since. The record outlives the launch that wrote it, so
/// better lyrics found next week still replace this week's, and rejecting
/// lyrics takes back a write from an earlier launch.
///
/// Entries encode as `"<unix timestamp>\t<fingerprint>"`: a fingerprint of
/// the written lines rather than the lyrics, which over a few hundred tracks
/// would bloat the preferences.
public enum MusicLyricsWriteRecord {
    /// Trimming kicks in above this many tracks…
    public static let entryLimit = 300

    /// …and takes the table down to this many, so trimming is occasional
    /// rather than once per write.
    public static let trimmedEntryCount = 200

    /// The table after LyricsX wrote `content` into Music for `trackId`.
    public static func recording(
        _ content: String,
        forTrackId trackId: String,
        in table: [String: String],
        at date: Date
    ) -> [String: String] {
        TimestampedEntryTable.recording(
            fingerprint(of: content),
            forTrackId: trackId,
            in: table,
            at: date,
            entryLimit: entryLimit,
            trimmedEntryCount: trimmedEntryCount
        )
    }

    /// Whether automatic writing may replace what Music holds for `trackId`:
    /// nothing at all, or text LyricsX wrote there itself and nobody edited.
    public static func allowsAutomaticWrite(
        over lyricsInMusic: String?,
        forTrackId trackId: String,
        in table: [String: String]
    ) -> Bool {
        guard let lyricsInMusic, !LyricsStoragePolicy.comparableLines(of: lyricsInMusic).isEmpty else {
            return true
        }
        return lyricsXWrote(lyricsInMusic, forTrackId: trackId, in: table)
    }

    /// Whether `lyricsInMusic` is, line for line, what the record says
    /// LyricsX wrote for `trackId`. Music may store the line breaks
    /// differently, and blank lines and the spaces around a line do not count.
    public static func lyricsXWrote(
        _ lyricsInMusic: String?,
        forTrackId trackId: String,
        in table: [String: String]
    ) -> Bool {
        guard let lyricsInMusic,
              !LyricsStoragePolicy.comparableLines(of: lyricsInMusic).isEmpty,
              let entry = table[trackId] else {
            return false
        }
        return TimestampedEntryTable.value(of: entry) == fingerprint(of: lyricsInMusic)
    }

    /// Returns whether the lyrics in Music match a recorded write to this
    /// track. The last write from this launch can still identify the text
    /// after its entry has been trimmed from the persistent table. Matching
    /// the lyrics on screen alone would also match the user's own lyrics.
    public static func hasRecordedWrite(
        _ content: String?,
        forTrackIdentifier trackIdentifier: String,
        in table: [String: String],
        lastWrite: (trackIdentifier: String, content: String)?
    ) -> Bool {
        if lyricsXWrote(content, forTrackId: trackIdentifier, in: table) {
            return true
        }
        guard let lastWrite, lastWrite.trackIdentifier == trackIdentifier else {
            return false
        }
        return LyricsStoragePolicy.clearsLyricsInMusicWhenRejected(
            lyricsInMusic: content,
            contentsLyricsXWrote: [lastWrite.content]
        )
    }

    private static func fingerprint(of lyricsText: String) -> String {
        StableFingerprint.hexadecimal(of: LyricsStoragePolicy.comparableLines(of: lyricsText).joined(separator: "\n"))
    }
}
