import Foundation
import Testing
@testable import LyricsPolicies

@Suite("Embedded lyrics offset write-back")
struct EmbeddedLyricsWriteBackTests {
    /// A timing adjustment must preserve the original words, translations and word
    /// timings.
    @Test
    func shiftsOnlyLeadingTagsAndKeepsAttachmentsAndLineEndings() {
        let original = "[ti:原文]\r\n[offset:200]\r\n[0:2.5][01:00]  製作 [二]  \r\n\r\n"
            + "[00:02.50][tr:en]Credits\r[00:02.50][tr:ja]制作\n[00:02.50][tt]<0,0><400,2><900>\n保留"
        let expected = "[ti:原文]\r\n[00:02.000][00:59.500]  製作 [二]  \r\n\r\n"
            + "[00:02.000][tr:en]Credits\r[00:02.000][tr:ja]制作\n[00:02.000][tt]<0,0><400,2><900>\n保留"
        #expect(EmbeddedLyricsWriteBack.shiftedContent(original, offset: 500) == expected)
    }

    /// The new offset replaces the original value, so returning to zero must also
    /// remove the old tag.
    @Test
    func zeroCancelsTheOriginalOffsetAndNegativeOffsetsDelayTheLine() {
        let text = "[ offset : -500 ]\n[00:59.900]Lyrics"
        #expect(EmbeddedLyricsWriteBack.shiftedContent(text, offset: 0) == "[00:59.900]Lyrics")
        #expect(EmbeddedLyricsWriteBack.shiftedContent(text, offset: -200) == "[01:00.100]Lyrics")
    }

    /// Merging two lines can hide one of them or attach its translation and
    /// word timings to the other. Even a collision late in the text cancels the write.
    @Test(arguments: [
        "[00:00.100]First\n[00:00.400]Second",
        "[00:00]Title\n[00:00.500]First",
        "[00:00.500][00:00.100]Repeated",
        "[00:00.100]First\n[00:00.100][tr]One\n[00:00.500]Second\n[00:00.500][tr]Two",
        "[00:00.400]First\n[00:00.400][tt]<0,0><400,2><900>\n[00:02]Later\n[00:00.100]Title",
    ])
    func skipsTheEntireWriteWhenDistinctTimesMeetAtZero(original: String) {
        let result = EmbeddedLyricsWriteBack.write(
            original: original,
            offset: 500,
            read: { original },
            replace: { _ in Issue.record("A collision must leave the original lyrics untouched") }
        )
        #expect(result == nil)
    }

    /// Enhanced LRC gives every word a time of its own, counted from the start
    /// of the track. Moving only the line would pull the words off their beat in
    /// every player that sings along, and in the user's own lyrics.
    @Test(arguments: [
        "[00:10.00]<00:10.00>Two <00:10.40>words",
        "[00:10.00]Two [00:10.40]words",
        "[00:05]Plain line\n[00:10.00]<00:10.00>Two <00:10.40>words",
    ])
    func skipsLyricsWhoseWordsHaveTimesOfTheirOwn(original: String) {
        #expect(EmbeddedLyricsWriteBack.shiftedContent(original, offset: -500) == nil)
    }

    /// LyricsKit reads lyrics one Unicode scalar at a time, so it sees a tag
    /// that a combining mark follows. Missing it here would leave that one line
    /// behind while the others move.
    @Test
    func shiftsATagFollowedByACombiningMark() {
        let text = "[00:05.000]\u{301}Marked\n[00:06.000]Plain"
        #expect(EmbeddedLyricsWriteBack.shiftedContent(text, offset: -500) == "[00:05.500]\u{301}Marked\n[00:06.500]Plain")
    }

    /// Credits often share a timestamp. Different spellings of the same time
    /// still identify one original position, even when it moves to zero.
    @Test(arguments: ["[00:00][00:00.00]", "[00:00.1][00:00.100]"])
    func keepsExistingSharedTimes(tags: String) {
        let text = tags + "Credits\n[00:01]First"
        let expected = "[00:00.000][00:00.000]Credits\n[00:00.500]First"
        #expect(EmbeddedLyricsWriteBack.shiftedContent(text, offset: 500) == expected)
    }

    /// A single early line can lose part of the advance without losing its
    /// attachments. The word timings stay relative to the clamped line start.
    @Test
    func allowsOneClampedLineWithWordTimings() {
        let text = "[00:00.1]First\n[00:00.100][tt]<0,0><400,2><900>\n[00:01]Second"
        let expected = "[00:00.000]First\n[00:00.000][tt]<0,0><400,2><900>\n[00:00.500]Second"
        #expect(EmbeddedLyricsWriteBack.shiftedContent(text, offset: 500) == expected)
    }

    /// The user may have written a new candidate or edited Music directly since
    /// loading the lyrics. A failed read cannot rule out either change.
    @Test(arguments: [nil, "", "[00:05]New candidate", "[00:05]Old ", "[00:05]Old\n[00:05][tr]新增"] as [String?])
    func neverReplacesMissingOrChangedText(current: String?) {
        let result = EmbeddedLyricsWriteBack.write(
            original: "[00:05]Old",
            offset: 100,
            read: { current },
            replace: { _ in Issue.record("Unexpected write") }
        )
        #expect(result == nil)
    }

    /// Music may normalize line endings when saving. Before the write, even a
    /// change in line endings means the original has changed.
    @Test(arguments: ["\r", "\r\n"])
    func acceptsLineEndingChangesOnlyAfterWriting(ending: String) {
        let original = "[00:01]A\n[00:02]B"
        var field = original.replacingOccurrences(of: "\n", with: ending)
        let skipped = EmbeddedLyricsWriteBack.write(
            original: original,
            offset: 100,
            read: { field },
            replace: { _ in Issue.record("The original changed before writing") }
        )
        #expect(skipped == nil)

        field = original
        let saved = EmbeddedLyricsWriteBack.write(
            original: original,
            offset: 100,
            read: { field },
            replace: { field = $0.replacingOccurrences(of: "\n", with: ending) }
        )
        #expect(saved == "[00:00.900]A\(ending)[00:01.900]B")
    }

    /// Music can ignore a write without reporting an error. The local adjustment
    /// must survive until the new text is read back.
    @Test
    func onlyAVerifiedWriteCanRetireTheOverride() {
        let original = "[00:05]Old"
        var field = original
        let failed = EmbeddedLyricsWriteBack.write(
            original: original,
            offset: 100,
            read: { field },
            replace: { _ in }
        )
        #expect(failed == nil)
        let saved = EmbeddedLyricsWriteBack.write(
            original: original,
            offset: 100,
            read: { field },
            replace: { field = $0 }
        )
        #expect(saved == "[00:04.900]Old")
        #expect(saved == field)
    }

    /// If any timestamp cannot be shifted safely, leaving the whole field alone
    /// keeps the lines in sync.
    @Test
    func skipsUntimedTextAndOutOfRangeTimes() {
        for text in ["No timing", "[00:05]A\n[999999999999999999:01]B"] {
            #expect(EmbeddedLyricsWriteBack.shiftedContent(text, offset: 100) == nil)
        }
    }
}
