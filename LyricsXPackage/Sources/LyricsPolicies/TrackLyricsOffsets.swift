import Foundation
import LyricsKit

/// Per-track overrides for lyric offsets that are not in the source yet: a source
/// LyricsX does not update in place, or an adjustment still waiting for the write
/// that puts it there.
///
/// Kept in the preferences beside the other per-track tables and encoded the
/// same way (`TimestampedEntryTable`): `"<unix timestamp>\t<fingerprint>\t<offset>"`.
public struct TrackLyricsOffsets: Equatable, Sendable {
    /// Trimming kicks in above this many tracks…
    public static let entryLimit = 2000

    /// …and takes the table down to this many. Both are well above the other
    /// tables' ceilings: a trimmed entry is an adjustment the user has to make
    /// again, and one entry is under 60 bytes.
    public static let trimmedEntryCount = 1800

    private static let fieldSeparator: Character = "\t"

    /// The source as read, independent of adjustments to the displayed lyrics.
    public struct Source: Equatable, Sendable {
        public let fileURL: URL?
        /// The lyrics came from the player's own lyrics field, not from a file.
        public let isEmbedded: Bool
        public private(set) var offset: Int
        private let contentDigest: String

        public init(lyrics: Lyrics, fileURL: URL?, isEmbedded: Bool = false) {
            self.fileURL = fileURL
            self.isEmbedded = isEmbedded
            self.offset = lyrics.offset
            self.contentDigest = StableFingerprint.hexadecimal(of: lyrics.timedContentFingerprint)
        }

        var fingerprint: String {
            "\(contentDigest):\(offset)"
        }

        fileprivate func writtenBack(offset: Int) -> Self {
            var source = self
            source.offset = offset
            return source
        }
    }

    /// Track id -> entry, as the preferences store it.
    public private(set) var table: [String: String]

    public init(table: [String: String] = [:]) {
        self.table = table
    }

    /// Records what the user set. It waits here until the source holds it, even
    /// when the next save writes that source: before then the user can put
    /// other lyrics on screen and come back, or the app can quit unexpectedly.
    /// Returns whether the table changed.
    public mutating func recordAdjustment(
        _ offset: Int,
        for trackID: String,
        source: Source,
        at date: Date
    ) -> Bool {
        // Back at the source's own offset, an override has nothing to add.
        if offset == source.offset {
            return removeOffset(for: trackID, fingerprint: source.fingerprint)
        }
        setOffset(offset, for: trackID, fingerprint: source.fingerprint, at: date)
        return true
    }

    public func restoration(
        for trackID: String,
        source: Source,
        writesBackInPlace: Bool
    ) -> (offset: Int, needsPersist: Bool)? {
        guard let offset = offset(for: trackID, fingerprint: source.fingerprint) else { return nil }
        return (offset, writesBackInPlace && offset != source.offset)
    }

    /// Called with the destination of a successful save.
    public mutating func recordWriteBack(
        for trackID: String,
        source: Source,
        savedFileURL: URL,
        offset: Int
    ) -> (source: Source, removedOverride: Bool)? {
        guard source.fileURL == savedFileURL else { return nil }
        let removed = removeOffset(for: trackID, fingerprint: source.fingerprint)
        return (source.writtenBack(offset: offset), removed)
    }

    /// Returns true only when the confirmed write removes the pending adjustment.
    public mutating func recordEmbeddedWriteBack(
        for trackID: String,
        source: Source,
        offset: Int
    ) -> Bool {
        guard source.isEmbedded,
              self.offset(for: trackID, fingerprint: source.fingerprint) == offset else {
            return false
        }
        return removeOffset(for: trackID, fingerprint: source.fingerprint)
    }

    /// A nil offset leaves the source's tag in effect. Zero can override a nonzero tag.
    func offset(for trackID: String, fingerprint: String) -> Int? {
        guard let entry = table[trackID] else { return nil }
        let fields = TimestampedEntryTable.value(of: entry).split(separator: Self.fieldSeparator, omittingEmptySubsequences: false)
        guard fields.count == 2, fields[0] == fingerprint else { return nil }
        return Int(fields[1])
    }

    mutating func setOffset(_ offset: Int, for trackID: String, fingerprint: String, at date: Date) {
        table = TimestampedEntryTable.recording(
            "\(fingerprint)\(Self.fieldSeparator)\(offset)",
            forTrackId: trackID,
            in: table,
            at: date,
            entryLimit: Self.entryLimit,
            trimmedEntryCount: Self.trimmedEntryCount
        )
    }

    private mutating func removeOffset(for trackID: String, fingerprint: String) -> Bool {
        guard offset(for: trackID, fingerprint: fingerprint) != nil else { return false }
        table.removeValue(forKey: trackID)
        return true
    }
}
