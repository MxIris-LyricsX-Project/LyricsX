import Foundation
import Testing
import LyricsFoundation
@testable import LyricsPolicies

private let adjustedLyricsFile = """
[ti:无限]
[offset:-600]
[00:00.000]无限 - F.I.R.飞儿乐团
[00:12.720]In a small island
[00:12.720][tr:zh-Hans]某座小岛上
[00:13.410]People are still building there
[00:13.410][tt]<0,0><400,7><900,10><1500>
"""

/// A player that ignores `[offset:]` must still see the adjusted times, and a
/// player that reads it must not apply the offset a second time.
@Test
func theOffsetMovesIntoEveryLineTimeAndItsTagIsLeftOut() throws {
    let lyrics = try #require(Lyrics(adjustedLyricsFile))
    let shifted = try #require(lyrics.withOffsetInLineTimes)
    let written = try #require(Lyrics(shifted.description))

    #expect(written.idTags[.offset] == nil)
    #expect(written.offset == 0)
    #expect(written.lines.map(\.timeTag) == ["00:00.600", "00:13.320", "00:14.010"])
    #expect(written.idTags[.title] == "无限")
}

/// Translations and word timings belong to their line: they move with it.
@Test
func attachmentsMoveWithTheirLine() throws {
    let lyrics = try #require(Lyrics(adjustedLyricsFile))
    let shifted = try #require(lyrics.withOffsetInLineTimes)
    let written = try #require(Lyrics(shifted.description))

    #expect(written.lines[1].attachments.translation() == "某座小岛上")
    #expect(
        written.lines[2].attachments[.timetag] == lyrics.lines[2].attachments[.timetag]
    )
}

/// The lyrics on screen keep their own times: the panel and saved
/// translations recognise a line by them.
@Test
func theLyricsOnScreenKeepTheirTimesAndOffset() throws {
    let lyrics = try #require(Lyrics(adjustedLyricsFile))
    _ = lyrics.withOffsetInLineTimes

    #expect(lyrics.offset == -600)
    #expect(lyrics.lines.map(\.timeTag) == ["00:00.000", "00:12.720", "00:13.410"])
}

/// An offset that shows the lyrics earlier would put the opening line before
/// the track starts; it waits at zero.
@Test
func aLinePushedBeforeTheStartWaitsAtZero() throws {
    let lyrics = try #require(Lyrics("[offset:800]\n[00:00.500]Intro\n[00:02.000]Verse"))
    let shifted = try #require(lyrics.withOffsetInLineTimes)
    let written = try #require(Lyrics(shifted.description))

    #expect(written.lines.map(\.timeTag) == ["00:00.000", "00:01.200"])
    #expect(written.lines.map(\.content) == ["Intro", "Verse"])
}

/// Translations and word timings are read back by their line's time, so two
/// lines that meet at zero would swap or lose them, and nothing could tell the
/// two times apart again. Such lyrics keep their `[offset:]` tag instead.
@Test(arguments: [
    "[offset:1000]\n[00:00.500]First\n[00:00.500][tr:zh-Hans]第一\n[00:00.900]Second\n[00:00.900][tr:zh-Hans]第二\n[00:05.000]Third",
    "[offset:500]\n[00:00.000]Title\n[00:00.500]Intro",
    "[offset:300]\n[00:00.100]First\n[00:00.101]Second",
])
func linesThatWouldMeetAtZeroAreNotShifted(text: String) throws {
    let lyrics = try #require(Lyrics(text))
    #expect(lyrics.withOffsetInLineTimes == nil)
}

/// Enhanced LRC gives every word a time of its own, counted from the start of
/// the track. LyricsKit reads those as text, so they would stay behind.
@Test(arguments: [
    "[offset:500]\n[00:10.000]<00:10.000>Two <00:10.400>words",
    "[offset:500]\n[00:10.000]Two [00:10.400]words",
])
func linesWithWordTimesOfTheirOwnAreNotShifted(text: String) throws {
    let lyrics = try #require(Lyrics(text))
    #expect(lyrics.withOffsetInLineTimes == nil)
}

/// Lyrics come from the network and from files: no number in them may stop the app.
@Test(arguments: [
    "[offset:500]\n[999999999999999999:01]Line",
    "[offset:-9223372036854775808]\n[00:01.000]Line",
])
func timesOutOfRangeAreNotShifted(text: String) throws {
    let lyrics = try #require(Lyrics(text))
    #expect(lyrics.withOffsetInLineTimes == nil)
}

/// 64.1 less 4.1 is a hair under 60 in binary, which would print as a line at
/// "00:60.000".
@Test
func shiftedTimesAreWholeMilliseconds() throws {
    let lyrics = try #require(Lyrics("[offset:4100]\n[01:04.100]Line"))
    #expect(lyrics.withOffsetInLineTimes?.lines.map(\.timeTag) == ["01:00.000"])
}

/// Credits often share one time already; moving them together loses nothing.
@Test
func linesThatAlreadyShareATimeMoveTogether() throws {
    let lyrics = try #require(Lyrics("[offset:500]\n[00:00.200]Words\n[00:00.200]Music\n[00:02.000]Verse"))
    #expect(lyrics.withOffsetInLineTimes?.lines.map(\.timeTag) == ["00:00.000", "00:00.000", "00:01.500"])
}

/// Without an offset the times stay as they are, whatever they are.
@Test
func lyricsWithoutAnOffsetKeepTheirTimes() throws {
    let lyrics = try #require(Lyrics("[00:00.000]Title\n[00:00.500]Intro"))
    #expect(lyrics.withOffsetInLineTimes?.lines.map(\.timeTag) == ["00:00.000", "00:00.500"])
}

/// Files beside a track are read by other players; LyricsX's own library
/// keeps the tag, because saved translations match a source's lines by time.
@Test
func onlyTheUsersOwnFileGetsTheOffsetInItsLineTimes() {
    let library = URL(fileURLWithPath: "/Users/me/Music/LyricsX")
    let custom = URL(fileURLWithPath: "/Volumes/Lyrics")
    let besideTrack = URL(fileURLWithPath: "/Users/me/Music/Album/Song.lrc")

    func putsOffsetInLineTimes(savingTo fileURL: URL, readFrom localURL: URL?) -> Bool {
        LyricsStoragePolicy.putsOffsetInLineTimes(
            savingTo: fileURL,
            readFrom: localURL,
            defaultDirectoryURL: library,
            customDirectoryURL: custom
        )
    }

    #expect(putsOffsetInLineTimes(savingTo: besideTrack, readFrom: besideTrack))
    for directory in [library, custom] {
        let copy = directory.appendingPathComponent("Song - Artist.lrcx")
        #expect(!putsOffsetInLineTimes(savingTo: copy, readFrom: copy))
        #expect(!putsOffsetInLineTimes(savingTo: copy, readFrom: besideTrack))
        #expect(!putsOffsetInLineTimes(savingTo: copy, readFrom: nil))
    }
}
