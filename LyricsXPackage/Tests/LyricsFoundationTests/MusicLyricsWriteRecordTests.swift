import Foundation
import Testing
import LyricsPolicies

private let trackId = "A1B2C3D4E5F60718"
private let otherTrackId = "0F1E2D3C4B5A6978"
private let writtenLyrics = "[00:01.00]First line\n[00:05.00]Second line"
private let writeDate = Date(timeIntervalSince1970: 1_800_000_000)

// MARK: - Automatic writing

@Test(arguments: [nil, "", " \n\r\n "] as [String?])
func automaticWritingFillsAnEmptyLyricsField(lyricsInMusic: String?) {
    #expect(MusicLyricsWriteRecord.allowsAutomaticWrite(over: lyricsInMusic, forTrackId: trackId, in: [:]))
}

/// LyricsX cannot read plain-text lyrics, so it searches past them; writing
/// what it found over them lost the user's own lyrics for good.
@Test
func automaticWritingLeavesTheUsersOwnLyricsAlone() {
    #expect(!MusicLyricsWriteRecord.allowsAutomaticWrite(
        over: "Lyrics I typed in myself",
        forTrackId: trackId,
        in: [:]
    ))
}

/// Text LyricsX wrote itself may be replaced by better lyrics found later —
/// in a later launch too, which is why the record is kept in the preferences.
@Test
func automaticWritingReplacesWhatLyricsXWroteThereEarlier() {
    let table = MusicLyricsWriteRecord.recording(writtenLyrics, forTrackId: trackId, in: [:], at: writeDate)

    #expect(MusicLyricsWriteRecord.allowsAutomaticWrite(over: writtenLyrics, forTrackId: trackId, in: table))
}

@Test(arguments: [
    "[00:01.00]First line\r\n[00:05.00]Second line",
    "[00:01.00]First line\r[00:05.00]Second line",
    "\n[00:01.00]First line  \n\n[00:05.00]Second line\n",
])
func lyricsXsTextStillCountsWhenMusicStoresItsLineBreaksDifferently(lyricsInMusic: String) {
    let table = MusicLyricsWriteRecord.recording(writtenLyrics, forTrackId: trackId, in: [:], at: writeDate)

    #expect(MusicLyricsWriteRecord.allowsAutomaticWrite(over: lyricsInMusic, forTrackId: trackId, in: table))
}

/// Once the user edits what LyricsX wrote, the lyrics are theirs.
@Test
func automaticWritingLeavesLyricsXsTextAloneOnceTheUserEditedIt() {
    let table = MusicLyricsWriteRecord.recording(writtenLyrics, forTrackId: trackId, in: [:], at: writeDate)

    #expect(!MusicLyricsWriteRecord.allowsAutomaticWrite(
        over: writtenLyrics + "\n[00:09.00]A line the user added",
        forTrackId: trackId,
        in: table
    ))
}

/// The record is per track: the same text LyricsX wrote for another track
/// says nothing about who wrote it into this one.
@Test
func whatLyricsXWroteForAnotherTrackDoesNotCount() {
    let table = MusicLyricsWriteRecord.recording(writtenLyrics, forTrackId: otherTrackId, in: [:], at: writeDate)

    #expect(!MusicLyricsWriteRecord.allowsAutomaticWrite(over: writtenLyrics, forTrackId: trackId, in: table))
}

/// A newer write replaces the track's entry rather than piling up beside it.
@Test
func onlyTheLatestWriteForATrackCounts() {
    var table = MusicLyricsWriteRecord.recording(writtenLyrics, forTrackId: trackId, in: [:], at: writeDate)
    table = MusicLyricsWriteRecord.recording(
        "[00:02.00]Better lyrics",
        forTrackId: trackId,
        in: table,
        at: writeDate.addingTimeInterval(60)
    )

    #expect(!MusicLyricsWriteRecord.lyricsXWrote(writtenLyrics, forTrackId: trackId, in: table))
    #expect(MusicLyricsWriteRecord.lyricsXWrote("[00:02.00]Better lyrics", forTrackId: trackId, in: table))
}

// MARK: - Rejected lyrics

/// Rejecting lyrics takes back a write from an earlier launch too, which the
/// in-memory record of the last write could not see.
@Test
func theRecordRecognizesAWriteFromAnEarlierLaunch() {
    let table = MusicLyricsWriteRecord.recording(writtenLyrics, forTrackId: trackId, in: [:], at: writeDate)

    #expect(MusicLyricsWriteRecord.lyricsXWrote(writtenLyrics, forTrackId: trackId, in: table))
}

@Test(arguments: [nil, ""] as [String?])
func anEmptyFieldIsNotSomethingLyricsXWrote(lyricsInMusic: String?) {
    let table = MusicLyricsWriteRecord.recording("", forTrackId: trackId, in: [:], at: writeDate)

    #expect(!MusicLyricsWriteRecord.lyricsXWrote(lyricsInMusic, forTrackId: trackId, in: table))
}

/// Rejecting lyrics or shifting their timestamps must leave the user's own
/// lyrics alone. Either record can establish a write to the same track, but
/// only while Music still holds the text LyricsX put there.
@Test
func onlyMatchingWritesEstablishOwnership() {
    let table = MusicLyricsWriteRecord.recording(writtenLyrics, forTrackId: trackId, in: [:], at: writeDate)
    let lastWrite = (trackId, writtenLyrics)

    #expect(!MusicLyricsWriteRecord.hasRecordedWrite(writtenLyrics, forTrackIdentifier: trackId, in: [:], lastWrite: nil))
    #expect(!MusicLyricsWriteRecord.hasRecordedWrite(
        writtenLyrics,
        forTrackIdentifier: otherTrackId,
        in: table,
        lastWrite: lastWrite
    ))
    #expect(!MusicLyricsWriteRecord.hasRecordedWrite(
        writtenLyrics + "!",
        forTrackIdentifier: trackId,
        in: table,
        lastWrite: lastWrite
    ))
    #expect(MusicLyricsWriteRecord.hasRecordedWrite(writtenLyrics, forTrackIdentifier: trackId, in: table, lastWrite: nil))
    #expect(MusicLyricsWriteRecord.hasRecordedWrite(writtenLyrics, forTrackIdentifier: trackId, in: [:], lastWrite: lastWrite))
}

// MARK: - Size

/// The record lives in the preferences, so it keeps a fingerprint rather
/// than the lyrics and drops the oldest tracks past its ceiling.
@Test
func pastTheCeilingTheOldestWritesAreForgotten() {
    var table: [String: String] = [:]
    for index in 0 ... MusicLyricsWriteRecord.entryLimit {
        table = MusicLyricsWriteRecord.recording(
            writtenLyrics,
            forTrackId: "track-\(index)",
            in: table,
            at: writeDate.addingTimeInterval(TimeInterval(index))
        )
    }

    #expect(table.count == MusicLyricsWriteRecord.trimmedEntryCount)
    #expect(!MusicLyricsWriteRecord.lyricsXWrote(writtenLyrics, forTrackId: "track-0", in: table))
    #expect(MusicLyricsWriteRecord.lyricsXWrote(
        writtenLyrics,
        forTrackId: "track-\(MusicLyricsWriteRecord.entryLimit)",
        in: table
    ))
}

@Test
func theRecordKeepsAFingerprintRatherThanTheLyrics() throws {
    let table = MusicLyricsWriteRecord.recording(writtenLyrics, forTrackId: trackId, in: [:], at: writeDate)
    let entry = try #require(table[trackId])

    #expect(!entry.contains("First line"))
}
