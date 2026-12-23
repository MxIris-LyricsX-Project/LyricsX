import Combine
import Foundation
import LyricsAppCore
import LyricsFoundation
import LyricsUtilities
import Testing

/// Saves real files into a temporary folder and reads them back.
@Suite("Saving lyrics with an offset")
struct LyricsSavingTests {
    private let originalText = "[00:10.000]Line\n[00:10.000][tr:zh-Hans]译文\n[00:12.500]Next"

    @Test("a file beside the track gets the offset in its line times")
    func besideTrackFileGetsShiftedTimes() throws {
        let environment = try LyricsOffsetTestEnvironment()
        try originalText.write(to: environment.besideTrackURL, atomically: true, encoding: .utf8)
        try environment.withSettings(writesBackBesideTrack: true) {
            let lyrics = try environment.load(environment.track()).lyrics
            lyrics.offset = 500
            #expect(performOnLyricsDisplayQueue { lyrics.persist() })

            let written = try #require(Lyrics(String(contentsOf: environment.besideTrackURL, encoding: .utf8)))
            #expect(written.idTags[.offset] == nil)
            #expect(written.lines.map(\.position) == [9.5, 12])
            #expect(written.lines[0].attachments.translation() == "译文")
            // Only the file changes: the panel recognises its lines by time.
            #expect(lyrics.lines.map(\.position) == [10, 12.5])
            #expect(lyrics.offset == 500)
        }
    }

    @Test("opening lines that would meet at zero keep their times, translations and an offset tag")
    func linesThatWouldMeetAtZeroKeepTheTag() throws {
        let environment = try LyricsOffsetTestEnvironment()
        let text = "[00:00.500]First\n[00:00.500][tr:zh-Hans]第一\n[00:00.900]Second\n[00:00.900][tr:zh-Hans]第二"
        try text.write(to: environment.besideTrackURL, atomically: true, encoding: .utf8)
        try environment.withSettings(writesBackBesideTrack: true) {
            let lyrics = try environment.load(environment.track()).lyrics
            lyrics.offset = 1000
            #expect(performOnLyricsDisplayQueue { lyrics.persist() })

            let written = try #require(Lyrics(String(contentsOf: environment.besideTrackURL, encoding: .utf8)))
            #expect(written.offset == 1000)
            #expect(written.lines.map(\.position) == [0.5, 0.9])
            #expect(written.lines.map { $0.attachments.translation() } == ["第一", "第二"])
        }
    }

    @Test("a copy in the library keeps the times and the offset tag, and the user's file is untouched")
    func libraryCopyKeepsTheTag() throws {
        let environment = try LyricsOffsetTestEnvironment()
        try originalText.write(to: environment.besideTrackURL, atomically: true, encoding: .utf8)
        try environment.withSettings(writesBackBesideTrack: false) {
            let lyrics = try environment.load(environment.track()).lyrics
            lyrics.offset = 500
            #expect(performOnLyricsDisplayQueue { lyrics.persist() })

            let copyURL = try #require(lyrics.metadata.localURL)
            #expect(LyricsStoragePolicy.contains(copyURL, in: environment.libraryFolderURL))
            let copy = try #require(Lyrics(String(contentsOf: copyURL, encoding: .utf8)))
            #expect(copy.offset == 500)
            #expect(copy.lines.map(\.position) == [10, 12.5])
            #expect(try String(contentsOf: environment.besideTrackURL, encoding: .utf8) == originalText)
        }
    }

    @Test("a save is announced once with its file, and a failed one not at all")
    func onlySuccessfulSavesAreAnnounced() throws {
        let environment = try LyricsOffsetTestEnvironment()
        try originalText.write(to: environment.besideTrackURL, atomically: true, encoding: .utf8)
        try environment.withSettings(writesBackBesideTrack: true) {
            let lyrics = try environment.load(environment.track()).lyrics
            var savedFileURLs: [URL] = []
            let subscription = LyricsSaveEvents.didSave
                .filter { $0.lyrics === lyrics }
                .sink { savedFileURLs.append($0.fileURL) }
            defer { subscription.cancel() }

            #expect(performOnLyricsDisplayQueue { lyrics.persist() })
            #expect(savedFileURLs == [environment.besideTrackURL])

            // The folder it belongs in is a file, so there is nowhere to write.
            lyrics.metadata.localURL = environment.besideTrackURL.appending(path: "Song.lrcx")
            #expect(performOnLyricsDisplayQueue { lyrics.persist() } == false)
            #expect(savedFileURLs == [environment.besideTrackURL])
        }
    }
}
