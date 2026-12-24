import Foundation
import Testing
@testable import LyricsQuickLook

private typealias Line = LyricsPreviewDocument.Line

@Suite("Lyrics preview document")
struct LyricsPreviewDocumentTests {
    @Test("the title, artist and album come from the file's tags")
    func readsTheTags() {
        let document = LyricsPreviewDocument(
            lyricsText: "[ti:晴天]\n[ar:周杰伦]\n[al:叶惠美]\n[00:01.000]故事的小黄花",
            fallbackTitle: "File"
        )

        #expect(document.title == "晴天")
        #expect(document.artist == "周杰伦")
        #expect(document.album == "叶惠美")
    }

    @Test("lyrics without a title tag take the fallback title")
    func fallsBackToTheGivenTitle() {
        let document = LyricsPreviewDocument(lyricsText: "[00:01.000]Line", fallbackTitle: "Song - Artist")

        #expect(document.title == "Song - Artist")
        #expect(document.artist == nil)
        #expect(document.album == nil)
    }

    @Test("times read as minutes and seconds, rounded down, past the hour in minutes", arguments: [
        ("[00:12.803]", "00:12"),
        ("[00:59.999]", "00:59"),
        ("[01:00.000]", "01:00"),
        ("[75:03.500]", "75:03"),
    ])
    func formatsTimes(timeTag: String, timestamp: String) {
        let document = LyricsPreviewDocument(lyricsText: "\(timeTag)Line", fallbackTitle: "File")

        #expect(document.lines == [Line(timestamp: timestamp, text: "Line")])
    }

    @Test("times are the file's own, whatever its offset says")
    func leavesTheOffsetOut() {
        let document = LyricsPreviewDocument(lyricsText: "[offset:5000]\n[00:10.000]Line", fallbackTitle: "File")

        #expect(document.lines.first?.timestamp == "00:10")
    }

    @Test("a time too large to show leaves the line without one")
    func survivesAnAbsurdTime() {
        let document = LyricsPreviewDocument(lyricsText: "[99999999999999999999:00.000]Line", fallbackTitle: "File")

        #expect(document.lines == [Line(text: "Line")])
    }

    @Test("a time before the start of the track leaves the line without one")
    func leavesNegativeTimesOut() {
        let document = LyricsPreviewDocument(lyricsText: "[-1:30.000]Line", fallbackTitle: "File")

        #expect(document.lines == [Line(text: "Line")])
    }

    /// The parser takes any script's digits for a time and then traps on
    /// reading them, which would end the extension's process.
    @Test("times in other digits read like any other", arguments: ["[００:０１.５００]Line", "[٠٠:٠١]Line", "[00:０1]Line"])
    func readsTimesInOtherDigits(lyricsText: String) {
        let document = LyricsPreviewDocument(lyricsText: lyricsText, fallbackTitle: "File")

        #expect(document.lines == [Line(timestamp: "00:01", text: "Line")])
    }

    @Test("numerals that are no digits make no time, and no crash", arguments: ["[一:二]Not timed", "[00:½]Not timed"])
    func survivesNumeralsThatAreNoDigits(line: String) {
        let document = LyricsPreviewDocument(lyricsText: "\(line)\n[00:01.000]Line", fallbackTitle: "File")

        #expect(document.lines == [Line(timestamp: "00:01", text: "Line")])
    }

    @Test("a tag that is no time leaves the line's other times alone")
    func keepsTheTimesBesideATagThatIsNone() {
        let document = LyricsPreviewDocument(lyricsText: "[00:01.000][一:二]First\n[00:½][00:02.000]Second", fallbackTitle: "File")

        #expect(document.lines == [Line(timestamp: "00:01", text: "First"), Line(timestamp: "00:02", text: "Second")])
    }

    @Test("times given to single words inside a line stay out of the preview", arguments: [
        "[00:10.00]<00:10.00>Two <00:10.40>words",
        "[00:10.00]Two [00:10.40]words",
    ])
    func leavesTimesInsideTheLineOut(lyricsText: String) {
        let document = LyricsPreviewDocument(lyricsText: lyricsText, fallbackTitle: "File")

        #expect(document.lines == [Line(timestamp: "00:10", text: "Two words")])
    }

    @Test("numbers in brackets that are no word times stay in the text", arguments: ["John [3:16]", "Solo <1:23> again", "Odd <00:10.40] pair"])
    func keepsOtherNumbersInBrackets(text: String) {
        let document = LyricsPreviewDocument(lyricsText: "[00:10.00]\(text)", fallbackTitle: "File")

        #expect(document.lines == [Line(timestamp: "00:10", text: text)])
    }

    @Test("word timing and readings stay out of the preview")
    func leavesWordTimingOut() {
        let document = LyricsPreviewDocument(
            lyricsText: """
            [00:01.000]君の名は
            [00:01.000][tt]<0,0><230,1><460,2><690>
            [00:01.000][fu]<きみ,0,1><な,2,3>
            """,
            fallbackTitle: "File"
        )

        #expect(document.lines == [Line(timestamp: "00:01", text: "君の名は")])
    }

    @Test("a translation stays with the line it translates")
    func pairsTranslationsWithTheirLines() {
        let document = LyricsPreviewDocument(
            lyricsText: """
            [00:01.000]Someone I love
            [00:01.000][tr:zh-Hans]我爱的人
            [00:05.000]No translation here
            """,
            fallbackTitle: "File"
        )

        #expect(document.lines == [
            Line(timestamp: "00:01", text: "Someone I love", translation: "我爱的人"),
            Line(timestamp: "00:05", text: "No translation here"),
        ])
    }

    @Test("among several translations, the language covering the most lines is shown, and an untagged one fills in")
    func picksTheTranslationCoveringTheMostLines() {
        let document = LyricsPreviewDocument(
            lyricsText: """
            [00:01.000]一
            [00:01.000][tr:en]One
            [00:01.000][tr:fr]Un
            [00:02.000]二
            [00:02.000][tr:fr]Deux
            [00:03.000]三
            [00:03.000][tr]Three, in no named language
            """,
            fallbackTitle: "File"
        )

        #expect(document.lines.map(\.translation) == ["Un", "Deux", "Three, in no named language"])
    }

    @Test("an empty translation gives way to the next one")
    func skipsEmptyTranslations() {
        let document = LyricsPreviewDocument(
            lyricsText: """
            [00:01.000]一
            [00:01.000][tr:en]
            [00:01.000][tr]One
            """,
            fallbackTitle: "File"
        )

        #expect(document.lines == [Line(timestamp: "00:01", text: "一", translation: "One")])
    }

    @Test("blank lines make one gap between verses and none at the ends")
    func collapsesBlankLines() {
        let document = LyricsPreviewDocument(
            lyricsText: """
            [00:00.000]
            [00:01.000]First
            [00:02.000]
            [00:03.000]
            [00:04.000]Second
            [00:05.000]
            """,
            fallbackTitle: "File"
        )

        #expect(document.lines.map(\.text) == ["First", "", "Second"])
    }

    @Test("text without time tags is shown line by line as it is")
    func showsUntimedText() {
        let document = LyricsPreviewDocument(lyricsText: "[ti:Tag]\nFirst\n\n\nSecond\n", fallbackTitle: "File")

        #expect(document == LyricsPreviewDocument(
            title: "File",
            lines: [Line(text: "[ti:Tag]"), Line(text: "First"), Line(text: ""), Line(text: "Second")]
        ))
    }

    @Test("an empty file has a title and nothing else")
    func showsAnEmptyFile() {
        #expect(LyricsPreviewDocument(lyricsText: "", fallbackTitle: "File") == LyricsPreviewDocument(title: "File", lines: []))
    }

    @Test("Windows line endings add no blank lines", arguments: ["[00:01.000]First\r\n[00:02.000]Second\r\n", "First\r\nSecond\r\n"])
    func readsWindowsLineEndings(lyricsText: String) {
        let document = LyricsPreviewDocument(lyricsText: lyricsText, fallbackTitle: "File")

        #expect(document.lines.map(\.text) == ["First", "Second"])
    }
}

@Suite("Lyrics preview document from a file")
struct LyricsPreviewDocumentFileTests {
    private func document(named fileName: String = "Song.lrcx", containing data: Data) throws -> LyricsPreviewDocument {
        let directoryURL = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directoryURL) }
        let fileURL = directoryURL.appending(path: fileName)
        try data.write(to: fileURL)
        return try LyricsPreviewDocument(contentsOf: fileURL)
    }

    @Test("a file without a title tag is titled with its name, as the Finder shows it")
    func titlesWithTheFileName() throws {
        let document = try document(named: "Memories - Justin Bieber:Big Sean.lrcx", containing: Data("[00:01.000]Line".utf8))

        #expect(document.title == "Memories - Justin Bieber/Big Sean")
    }

    @Test("files in older encodings read as what they say", arguments: [
        (String.Encoding.utf16, "故事的小黄花\n从出生那年就飘着"),
        (.coreFoundation(.GB_18030_2000), "故事的小黄花\n从出生那年就飘着"),
        (.coreFoundation(.big5), "故事的小黃花\n從出生那年就飄著"),
        (.shiftJIS, "さくら さくら\n野山も里も"),
        (.coreFoundation(.EUC_KR), "보고 싶다\n이렇게 말하니까 더 보고 싶다"),
        // Among all the encodings the system finds none for this one.
        (.shiftJIS, "Innocence - Avril Lavigne (艾薇儿)\nLyrics by：Avril Lavigne/Evan Taubenfeld"),
        (.windowsCP1252, "Corazón partío\nDime que algo queda entre nosotros dos, que en tu habitación"),
    ])
    func readsOlderEncodings(encoding: String.Encoding, lyrics: String) throws {
        let lyricsLines = lyrics.components(separatedBy: "\n")
        let lyricsText = "[00:01.00]\(lyricsLines[0])\n[00:05.00]\(lyricsLines[1])\n"

        let document = try document(containing: #require(lyricsText.data(using: encoding)))

        #expect(document.lines.map(\.text) == lyricsLines)
    }

    @Test("a UTF-8 byte order mark does not hide the first tag")
    func readsPastAByteOrderMark() throws {
        let document = try document(containing: Data([0xEF, 0xBB, 0xBF]) + Data("[ti:Title]\n[00:01.000]Line".utf8))

        #expect(document.title == "Title")
    }

    @Test("a UTF-8 file with a damaged character still reads as UTF-8", arguments: [
        (Data("[00:01.00]Corazón partío\n[00:05.00]habitación é".utf8.dropLast()), ["Corazón partío", "habitación \u{FFFD}"]),
        (Data("[00:01.00]故事的小黄花\n[00:05.00]从出生那年就飘着".utf8.dropLast()), ["故事的小黄花", "从出生那年就飘\u{FFFD}"]),
        (Data("[00:01.00]Voilà".utf8) + [0xFF] + Data(" l'été\n[00:05.00]Déjà".utf8), ["Voilà\u{FFFD} l'été", "Déjà"]),
    ])
    func readsDamagedUTF8(data: Data, lyricsLines: [String]) throws {
        let document = try document(containing: data)

        #expect(document.lines.map(\.text) == lyricsLines)
    }

    @Test("a file in no known text encoding is an error")
    func rejectsUnknownEncodings() throws {
        let error = try #require(throws: CocoaError.self) {
            try document(containing: Data([0xFF, 0x81, 0xFF]))
        }

        #expect(error.code == .fileReadUnknownStringEncoding)
    }

    @Test("a file far larger than any lyrics is an error rather than a long wait")
    func rejectsHugeFiles() throws {
        let error = try #require(throws: CocoaError.self) {
            try document(containing: Data(repeating: UInt8(ascii: "\n"), count: 2_000_000))
        }

        #expect(error.code == .fileReadTooLarge)
    }

    @Test("a link to a huge file is as much of an error")
    func rejectsLinksToHugeFiles() throws {
        let directoryURL = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directoryURL) }
        let fileURL = directoryURL.appending(path: "Huge.lrcx")
        let linkURL = directoryURL.appending(path: "Link.lrcx")
        try Data(repeating: UInt8(ascii: "\n"), count: 2_000_000).write(to: fileURL)
        try FileManager.default.createSymbolicLink(at: linkURL, withDestinationURL: fileURL)

        let error = try #require(throws: CocoaError.self) {
            try LyricsPreviewDocument(contentsOf: linkURL)
        }

        #expect(error.code == .fileReadTooLarge)
    }
}

extension String.Encoding {
    fileprivate static func coreFoundation(_ encoding: CFStringEncodings) -> String.Encoding {
        String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(encoding.rawValue)))
    }
}
