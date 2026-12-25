import Foundation

/// The encoding shared by the per-track tables kept in the preferences —
/// hand picks (`LyricsSelectionOverrideTable`), what LyricsX wrote into
/// Music (`MusicLyricsWriteRecord`) and offsets (`TrackLyricsOffsets`): `"<unix timestamp>\t<value>"`, trimmed
/// oldest-first once a table passes its ceiling.
enum TimestampedEntryTable {
    private static let fieldSeparator: Character = "\t"

    /// The table with `value` recorded for `trackId` at `date`, trimmed down
    /// to `trimmedEntryCount` entries when it has grown past `entryLimit`.
    static func recording(
        _ value: String,
        forTrackId trackId: String,
        in table: [String: String],
        at date: Date,
        entryLimit: Int,
        trimmedEntryCount: Int
    ) -> [String: String] {
        var updatedTable = table
        updatedTable[trackId] = "\(date.timeIntervalSince1970)\(fieldSeparator)\(value)"
        guard updatedTable.count > entryLimit else {
            return updatedTable
        }
        // Sort by recency, breaking ties on the track id so trimming is
        // deterministic rather than dependent on dictionary ordering.
        let survivingTrackIds = Set(
            updatedTable
                .sorted { leftEntry, rightEntry in
                    let leftTimestamp = timestamp(of: leftEntry.value)
                    let rightTimestamp = timestamp(of: rightEntry.value)
                    if leftTimestamp == rightTimestamp {
                        return leftEntry.key < rightEntry.key
                    }
                    return leftTimestamp > rightTimestamp
                }
                .prefix(trimmedEntryCount)
                .map(\.key)
        )
        return updatedTable.filter { survivingTrackIds.contains($0.key) }
    }

    static func timestamp(of entry: String) -> TimeInterval {
        guard let separatorIndex = entry.firstIndex(of: fieldSeparator) else {
            return 0
        }
        return TimeInterval(entry[entry.startIndex ..< separatorIndex]) ?? 0
    }

    /// The value after the timestamp. An entry without one — written before
    /// the timestamp existed, or a hand-edited preference — is all value.
    static func value(of entry: String) -> String {
        guard let separatorIndex = entry.firstIndex(of: fieldSeparator) else {
            return entry
        }
        return String(entry[entry.index(after: separatorIndex)...])
    }
}

/// A fingerprint of a string that is the same in every process: 64-bit
/// FNV-1a over its UTF-8 bytes, as hexadecimal. `hashValue` will not do — it
/// is seeded differently in every process.
package enum StableFingerprint {
    package static func hexadecimal(of text: String) -> String {
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01B3
        }
        let hexadecimal = String(hash, radix: 16)
        return String(repeating: "0", count: 16 - hexadecimal.count) + hexadecimal
    }
}
