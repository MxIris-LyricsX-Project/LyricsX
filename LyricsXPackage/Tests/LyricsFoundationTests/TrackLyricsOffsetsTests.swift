import Foundation
import Testing
import LyricsFoundation
@testable import LyricsPolicies

@Suite("Per-track lyrics offsets")
struct TrackLyricsOffsetsTests {
    @Test
    func offsetsBelongToTheirTrackAndCanBeReplaced() {
        var offsets = TrackLyricsOffsets()
        offsets.setOffset(200, for: "track-a", fingerprint: "source", at: adjustmentDate)
        offsets.setOffset(-300, for: "track-b", fingerprint: "source", at: adjustmentDate)
        offsets.setOffset(500, for: "track-a", fingerprint: "source", at: adjustmentDate)

        #expect(offsets.offset(for: "track-a", fingerprint: "source") == 500)
        #expect(offsets.offset(for: "track-b", fingerprint: "source") == -300)
        #expect(offsets.offset(for: "track-c", fingerprint: "source") == nil)
    }

    @Test
    func replacementLyricsKeepTheirOwnOffsetUntilAdjusted() {
        var offsets = TrackLyricsOffsets()
        offsets.setOffset(200, for: "track", fingerprint: "original", at: adjustmentDate)

        #expect(offsets.offset(for: "track", fingerprint: "replacement") == nil)
        offsets.setOffset(-100, for: "track", fingerprint: "replacement", at: adjustmentDate)
        #expect(offsets.offset(for: "track", fingerprint: "original") == nil)
        #expect(offsets.offset(for: "track", fingerprint: "replacement") == -100)
    }

    @Test
    func zeroOverridesAnExistingTagAndSurvivesReload() {
        var offsets = TrackLyricsOffsets()
        offsets.setOffset(0, for: "track", fingerprint: "source", at: adjustmentDate)

        let reloaded = TrackLyricsOffsets(table: offsets.table)
        #expect(reloaded.offset(for: "track", fingerprint: "source") == 0)
        #expect(reloaded.offset(for: "track", fingerprint: "replacement") == nil)
    }

    /// The stored form: what a later version has to keep reading.
    @Test
    func savedOffsetsUseTrackIDsAsKeys() {
        let offsets = TrackLyricsOffsets(table: ["track": "1700000000.0\tsource\t250"])
        #expect(offsets.offset(for: "track", fingerprint: "source") == 250)

        var written = TrackLyricsOffsets()
        written.setOffset(250, for: "track", fingerprint: "source", at: adjustmentDate)
        #expect(written == offsets)
    }

    @Test(arguments: ["invalid", "1700000000.0\t200", "1700000000.0\tsource", "1700000000.0\tsource\tsoon"])
    func anEntryThatCannotBeReadLeavesTheSourceTagInEffect(entry: String) {
        let offsets = TrackLyricsOffsets(table: ["track": entry])
        #expect(offsets.offset(for: "track", fingerprint: "source") == nil)
    }

    /// Adjusting one more song than the table holds forgets the songs
    /// adjusted longest ago, never the new one.
    @Test
    func theTableForgetsTheOldestAdjustmentsFirst() {
        var table: [String: String] = [:]
        for index in 0 ..< TrackLyricsOffsets.entryLimit {
            table["track-\(index)"] = "\(1_600_000_000 + index).0\tsource\t100"
        }
        var offsets = TrackLyricsOffsets(table: table)
        offsets.setOffset(200, for: "new", fingerprint: "source", at: adjustmentDate)

        #expect(offsets.table.count == TrackLyricsOffsets.trimmedEntryCount)
        #expect(offsets.offset(for: "new", fingerprint: "source") == 200)
        #expect(offsets.offset(for: "track-0", fingerprint: "source") == nil)
        #expect(offsets.offset(for: "track-\(TrackLyricsOffsets.entryLimit - 1)", fingerprint: "source") == 100)
    }

    @Test
    func fingerprintUsesLineTextTimestampsAndOriginalOffset() throws {
        let lyrics = try #require(Lyrics("[00:10.000]Example"))
        let source = makeSource(lyrics)
        #expect(source.fingerprint == "e39a3b2ba12096bc:0")

        lyrics.offset = 300
        #expect(source.offset == 0)
        #expect(makeSource(lyrics).fingerprint != source.fingerprint)
        #expect(try makeSource(#require(Lyrics("[00:10.000]Replacement"))).fingerprint != source.fingerprint)
        #expect(try makeSource(#require(Lyrics("[00:11.000]Example"))).fingerprint != source.fingerprint)
    }

    @Test
    func cachedReselectionAndFreshLoadUseTheSameFingerprint() throws {
        let text = "[00:10.000]Example"
        let lyrics = try #require(Lyrics(text))
        let cachedSource = makeSource(lyrics)
        var offsets = TrackLyricsOffsets()
        let initialAdjustment = offsets.recordAdjustment(
            300, for: "track", source: cachedSource, at: adjustmentDate
        )
        #expect(initialAdjustment)
        lyrics.offset = try #require(offsets.restoration(for: "track", source: cachedSource, writesBackInPlace: false)).offset

        let reselected = try #require(offsets.restoration(for: "track", source: cachedSource, writesBackInPlace: false))
        #expect(reselected.offset == 300)
        #expect(!reselected.needsPersist)
        let nextAdjustment = offsets.recordAdjustment(
            400, for: "track", source: cachedSource, at: adjustmentDate
        )
        #expect(nextAdjustment)

        let freshSource = try makeSource(#require(Lyrics(text)))
        let restored = try #require(offsets.restoration(for: "track", source: freshSource, writesBackInPlace: false))
        #expect(restored.offset == 400)
    }

    /// Even one the next save writes into its source: other lyrics can take
    /// its place before that save, and then it is only here.
    @Test
    func everyAdjustmentWaitsForItsSource() throws {
        let source = try makeSource(#require(Lyrics("[00:10.000]Example")), fileURL: originalFile)
        var offsets = TrackLyricsOffsets()

        let recorded = offsets.recordAdjustment(100, for: "track", source: source, at: adjustmentDate)
        #expect(recorded)
        #expect(offsets.restoration(for: "track", source: source, writesBackInPlace: true)?.offset == 100)
        let replaced = offsets.recordAdjustment(400, for: "track", source: source, at: adjustmentDate)
        #expect(replaced)
        #expect(offsets.restoration(for: "track", source: source, writesBackInPlace: true)?.offset == 400)
    }

    @Test
    func restorationMarksOnlyADifferentWritableOffsetForSaving() throws {
        let source = try makeSource(#require(Lyrics("[offset:100]\n[00:10.000]Example")), fileURL: originalFile)
        let replacement = try makeSource(#require(Lyrics("[offset:200]\n[00:10.000]Example")), fileURL: originalFile)
        var offsets = TrackLyricsOffsets()
        offsets.setOffset(0, for: "override", fingerprint: source.fingerprint, at: adjustmentDate)
        offsets.setOffset(100, for: "same", fingerprint: source.fingerprint, at: adjustmentDate)

        let writable = try #require(offsets.restoration(for: "override", source: source, writesBackInPlace: true))
        #expect(writable.offset == 0)
        #expect(writable.needsPersist)
        #expect(offsets.restoration(for: "override", source: source, writesBackInPlace: false)?.needsPersist == false)
        #expect(offsets.restoration(for: "same", source: source, writesBackInPlace: true)?.needsPersist == false)
        #expect(offsets.restoration(for: "override", source: replacement, writesBackInPlace: true) == nil)
    }

    @Test
    func savingToTheOriginalFileRetiresOnlyTheMatchingOverrideAndRefreshesTheSource() throws {
        let source = try makeSource(#require(Lyrics("[00:10.000]Example")), fileURL: originalFile)
        let replacement = try makeSource(#require(Lyrics("[00:10.000]Replacement")), fileURL: originalFile)
        var offsets = TrackLyricsOffsets()
        offsets.setOffset(300, for: "track", fingerprint: source.fingerprint, at: adjustmentDate)

        let savedCopy = offsets.recordWriteBack(for: "track", source: source, savedFileURL: libraryCopy, offset: 300)
        #expect(savedCopy == nil)
        let unrelated = offsets.recordWriteBack(for: "track", source: replacement, savedFileURL: originalFile, offset: 200)
        #expect(unrelated?.removedOverride == false)
        #expect(offsets.restoration(for: "track", source: source, writesBackInPlace: true)?.offset == 300)

        let result = offsets.recordWriteBack(for: "track", source: source, savedFileURL: originalFile, offset: 300)
        let savedSource = try #require(result)
        #expect(savedSource.removedOverride)
        #expect(savedSource.source.offset == 300)
        #expect(offsets.restoration(for: "track", source: source, writesBackInPlace: true) == nil)
        let freshlyRead = try makeSource(#require(Lyrics("[offset:300]\n[00:10.000]Example")), fileURL: originalFile)
        #expect(savedSource.source == freshlyRead)
    }

    @Test
    func savingAnEmbeddedLyricsCopyKeepsTheOverride() throws {
        let source = try makeSource(#require(Lyrics("[00:10.000]Example")))
        var offsets = TrackLyricsOffsets()
        offsets.setOffset(300, for: "track", fingerprint: source.fingerprint, at: adjustmentDate)

        let savedCopy = offsets.recordWriteBack(for: "track", source: source, savedFileURL: libraryCopy, offset: 300)
        #expect(savedCopy == nil)
        #expect(offsets.restoration(for: "track", source: source, writesBackInPlace: false)?.offset == 300)
    }

    @Test
    func embeddedLyricsKeepEveryAdjustmentUntilThePlayerHoldsIt() throws {
        let source = try makeSource(#require(Lyrics("[offset:100]\n[00:10.000]Example")), isEmbedded: true)
        var offsets = TrackLyricsOffsets()

        let recorded = offsets.recordAdjustment(
            300, for: "track", source: source, at: adjustmentDate
        )
        #expect(recorded)
        let restored = try #require(offsets.restoration(for: "track", source: source, writesBackInPlace: true))
        #expect(restored.offset == 300)
        #expect(restored.needsPersist)

        let removed = offsets.recordEmbeddedWriteBack(for: "track", source: source, offset: 300)
        #expect(removed)
        #expect(offsets.restoration(for: "track", source: source, writesBackInPlace: true) == nil)
    }

    @Test
    func lateEmbeddedWriteDoesNotRetireANewerAdjustment() throws {
        let source = try makeSource(#require(Lyrics("[00:10.000]Example")), isEmbedded: true)
        var offsets = TrackLyricsOffsets()
        offsets.setOffset(500, for: "track", fingerprint: source.fingerprint, at: adjustmentDate)

        let removed = offsets.recordEmbeddedWriteBack(for: "track", source: source, offset: 300)
        #expect(!removed)
        #expect(offsets.restoration(for: "track", source: source, writesBackInPlace: true)?.offset == 500)
    }

    @Test
    func adjustingBackToTheSourceOffsetDropsTheOverride() throws {
        let embedded = try makeSource(#require(Lyrics("[00:10.000]Example")), isEmbedded: true)
        let readOnly = try makeSource(#require(Lyrics("[offset:200]\n[00:10.000]Example")), fileURL: originalFile)
        var offsets = TrackLyricsOffsets()

        let adjusted = offsets.recordAdjustment(
            300, for: "embedded", source: embedded, at: adjustmentDate
        )
        #expect(adjusted)
        let returned = offsets.recordAdjustment(
            0, for: "embedded", source: embedded, at: adjustmentDate
        )
        #expect(returned)
        #expect(offsets.restoration(for: "embedded", source: embedded, writesBackInPlace: true) == nil)
        let unchanged = offsets.recordAdjustment(
            0, for: "embedded", source: embedded, at: adjustmentDate
        )
        #expect(!unchanged)

        _ = offsets.recordAdjustment(
            500, for: "read-only", source: readOnly, at: adjustmentDate
        )
        let returnedToTag = offsets.recordAdjustment(
            200, for: "read-only", source: readOnly, at: adjustmentDate
        )
        #expect(returnedToTag)
        #expect(offsets.restoration(for: "read-only", source: readOnly, writesBackInPlace: false) == nil)
    }

    @Test
    func aFileSourceIsNotRetiredByAnEmbeddedWriteBack() throws {
        let source = try makeSource(#require(Lyrics("[00:10.000]Example")), fileURL: originalFile)
        var offsets = TrackLyricsOffsets()
        offsets.setOffset(300, for: "track", fingerprint: source.fingerprint, at: adjustmentDate)

        let removed = offsets.recordEmbeddedWriteBack(for: "track", source: source, offset: 300)
        #expect(!removed)
        #expect(offsets.restoration(for: "track", source: source, writesBackInPlace: true)?.offset == 300)
    }

    private let adjustmentDate = Date(timeIntervalSince1970: 1_700_000_000)
    private let originalFile = URL(fileURLWithPath: "/Music/Example.lrc")
    private let libraryCopy = URL(fileURLWithPath: "/LyricsX/Example.lrcx")

    private func makeSource(_ lyrics: Lyrics, fileURL: URL? = nil, isEmbedded: Bool = false) -> TrackLyricsOffsets.Source {
        TrackLyricsOffsets.Source(lyrics: lyrics, fileURL: fileURL, isEmbedded: isEmbedded)
    }
}
