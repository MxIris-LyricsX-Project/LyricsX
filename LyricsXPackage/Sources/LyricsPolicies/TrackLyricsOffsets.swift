import Foundation
import LyricsKit

/// Offsets the user set on a track's lyrics that the lyrics' source does not
/// hold yet: a source LyricsX does not update in place, or an adjustment still
/// waiting for the write that puts it there.
///
/// Every source of a track has an entry of its own, so choosing other lyrics
/// for a while loses nothing. Kept in the preferences beside the other
/// per-track tables and encoded the same way (`TimestampedEntryTable`):
/// `"<track id>\t<fingerprint>"` to `"<unix timestamp>\t<offset>"`.
public struct TrackLyricsOffsets: Equatable, Sendable {
    /// Trimming kicks in above this many entries…
    public static let entryLimit = 2000

    /// …and takes the table down to this many. Both are well above the other
    /// tables' ceilings: a trimmed entry is an adjustment the user has to make
    /// again, and one entry is under 100 bytes.
    public static let trimmedEntryCount = 1800

    /// Lyrics as their source holds them, whatever is done to the ones on screen.
    public struct Source: Equatable, Sendable {
        public let fileURL: URL?
        /// The lyrics came from the player's own lyrics field, not from a file.
        public let isEmbedded: Bool
        /// The source's own `[offset:]`.
        public let offset: Int
        /// How much of the offset on screen the source has in its line times.
        ///
        /// The lyrics on screen keep the times they were read with. Once a save
        /// has moved their offset into the times of the file, the two differ by
        /// this much. Zero for a source as read.
        public let offsetInLineTimes: Int
        private let contentDigest: String

        /// The source of `lyrics` as they were read.
        public init(lyrics: Lyrics, fileURL: URL?, isEmbedded: Bool = false) {
            self.init(lyrics: lyrics, fileURL: fileURL, isEmbedded: isEmbedded, offsetInLineTimes: 0)
        }

        /// The file the lyrics on screen were just saved to.
        /// - Parameters:
        ///   - savedLyrics: The lyrics as the file now holds them.
        ///   - displayedOffset: The offset of the ones on screen when saved.
        public init(savedLyrics: Lyrics, fileURL: URL, displayedOffset: Int) {
            self.init(
                lyrics: savedLyrics,
                fileURL: fileURL,
                isEmbedded: false,
                offsetInLineTimes: displayedOffset - savedLyrics.offset
            )
        }

        private init(lyrics: Lyrics, fileURL: URL?, isEmbedded: Bool, offsetInLineTimes: Int) {
            self.fileURL = fileURL
            self.isEmbedded = isEmbedded
            self.offset = lyrics.offset
            self.offsetInLineTimes = offsetInLineTimes
            self.contentDigest = StableFingerprint.hexadecimal(of: lyrics.timedContentFingerprint)
        }

        /// The offset at which the lyrics on screen show as the source says.
        public var displayedOffset: Int {
            offset + offsetInLineTimes
        }

        /// What the lyrics are and where they come from: the library copy of
        /// embedded lyrics has their very words and times, and an offset of its
        /// own. A file goes by its name and folder, not its whole path, so
        /// moving the music somewhere else keeps the offsets.
        var fingerprint: String {
            let place = isEmbedded ? "embedded" : fileURL?.pathComponents.suffix(2).joined(separator: "/") ?? ""
            return "\(contentDigest):\(offset):\(StableFingerprint.hexadecimal(of: place))"
        }
    }

    /// The entries as the preferences store them.
    public private(set) var table: [String: String]

    public init(table: [String: String] = [:]) {
        self.table = table
    }

    /// Records the offset the user set on the lyrics on screen. It waits here
    /// until the source holds it, even when the next save writes that source:
    /// before then the user can put other lyrics on screen and come back, or
    /// the app can quit unexpectedly. Returns whether the table changed.
    public mutating func recordAdjustment(
        _ displayedOffset: Int,
        for trackIdentifier: String,
        source: Source,
        at date: Date
    ) -> Bool {
        // Back at what the source says, there is nothing to remember.
        if displayedOffset == source.displayedOffset {
            return forgetAdjustment(for: trackIdentifier, source: source)
        }
        setOffset(
            displayedOffset - source.offsetInLineTimes,
            for: trackIdentifier,
            fingerprint: source.fingerprint,
            at: date
        )
        return true
    }

    /// The offset to show the source's lyrics with, when one is remembered.
    public func restoration(
        for trackIdentifier: String,
        source: Source,
        writesBackInPlace: Bool
    ) -> (displayedOffset: Int, needsPersist: Bool)? {
        guard let offset = offset(for: trackIdentifier, fingerprint: source.fingerprint) else { return nil }
        return (offset + source.offsetInLineTimes, writesBackInPlace && offset != source.offset)
    }

    /// Returns true only when the confirmed write removes the pending adjustment.
    public mutating func recordEmbeddedWriteBack(
        for trackIdentifier: String,
        source: Source,
        displayedOffset: Int
    ) -> Bool {
        guard source.isEmbedded,
              restoration(for: trackIdentifier, source: source, writesBackInPlace: false)?.displayedOffset == displayedOffset else {
            return false
        }
        return forgetAdjustment(for: trackIdentifier, source: source)
    }

    /// Moves the offset remembered for `source` from an identifier the track no
    /// longer goes by to the one it has now, whose own offset stays when it has
    /// one. Returns whether the table changed.
    public mutating func moveAdjustment(
        from formerTrackIdentifier: String,
        to trackIdentifier: String,
        source: Source
    ) -> Bool {
        let formerKey = Self.key(for: formerTrackIdentifier, fingerprint: source.fingerprint)
        guard let entry = table.removeValue(forKey: formerKey) else { return false }
        let key = Self.key(for: trackIdentifier, fingerprint: source.fingerprint)
        table[key] = table[key] ?? entry
        return true
    }

    /// Returns whether there was one.
    public mutating func forgetAdjustment(for trackIdentifier: String, source: Source) -> Bool {
        table.removeValue(forKey: Self.key(for: trackIdentifier, fingerprint: source.fingerprint)) != nil
    }

    /// Forgets what any track was to show instead of what `source` says.
    public mutating func forgetAdjustments(in source: Source) {
        let sourceKey = Self.key(for: "", fingerprint: source.fingerprint)
        table = table.filter { !$0.key.hasSuffix(sourceKey) }
    }

    /// A nil offset leaves the source's tag in effect. Zero can override a nonzero tag.
    func offset(for trackIdentifier: String, fingerprint: String) -> Int? {
        table[Self.key(for: trackIdentifier, fingerprint: fingerprint)].flatMap { Int(TimestampedEntryTable.value(of: $0)) }
    }

    mutating func setOffset(_ offset: Int, for trackIdentifier: String, fingerprint: String, at date: Date) {
        table = TimestampedEntryTable.recording(
            "\(offset)",
            forTrackId: Self.key(for: trackIdentifier, fingerprint: fingerprint),
            in: table,
            at: date,
            entryLimit: Self.entryLimit,
            trimmedEntryCount: Self.trimmedEntryCount
        )
    }

    private static func key(for trackIdentifier: String, fingerprint: String) -> String {
        "\(trackIdentifier)\t\(fingerprint)"
    }
}
