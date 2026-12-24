import Foundation
import Testing
@testable import LyricsQuickLook

private typealias Line = LyricsPreviewDocument.Line

/// The page, read back as XML and asked for what it holds.
private struct PreviewPage {
    private let document: XMLDocument

    init(_ previewDocument: LyricsPreviewDocument) throws {
        self.document = try XMLDocument(xmlString: previewDocument.html)
    }

    /// The text of every element `path` finds, in page order.
    func texts(at path: String) throws -> [String] {
        try document.nodes(forXPath: path).map { $0.stringValue ?? "" }
    }

    func count(of path: String) throws -> Int {
        try document.nodes(forXPath: path).count
    }
}

@Suite("Lyrics preview page")
struct LyricsPreviewHTMLTests {
    @Test("the page shows the title, the artist and album, then each line's time, lyrics and translation")
    func showsEverythingInOrder() throws {
        let page = try PreviewPage(LyricsPreviewDocument(
            title: "Song",
            artist: "Artist",
            album: "Album",
            lines: [
                Line(timestamp: "00:01", text: "First", translation: "第一"),
                Line(text: ""),
                Line(timestamp: "00:05", text: "Second"),
            ]
        ))

        #expect(try page.texts(at: "/html/body/header/*") == ["Song", "Artist — Album"])
        #expect(try page.texts(at: "/html/body/main/div/*") == ["00:01", "First", "第一", "00:05", "Second"])
        #expect(try page.texts(at: "/html/body/main/div/@class") == ["line", "gap", "line"])
        #expect(try page.texts(at: "//*[@class='translation']") == ["第一"])
    }

    @Test("markup in the lyrics is shown as text")
    func escapesMarkup() throws {
        let text = #"<b>"Rock & Roll"</b> '<script>alert(1)</script>"#
        let page = try PreviewPage(LyricsPreviewDocument(
            title: text,
            artist: text,
            lines: [Line(timestamp: "00:01", text: text, translation: text)]
        ))

        #expect(try page.texts(at: "//h1 | //p") == [text, text, text, text])
        #expect(try page.count(of: "//b | //script") == 0)
    }

    @Test("control characters in the lyrics stay out of the page")
    func dropsControlCharacters() throws {
        let text = "One\u{0}\u{1}\u{B}\u{1F} two\u{FFFF}"
        let page = try PreviewPage(LyricsPreviewDocument(title: text, lines: [Line(timestamp: "00:01", text: text)]))

        #expect(try page.texts(at: "//h1 | //main//p") == ["One two", "One two"])
    }

    @Test("a missing artist or album leaves nothing behind", arguments: [
        (String?.none, String?.none, ["Song"]),
        ("Artist", nil, ["Song", "Artist"]),
        (nil, "Album", ["Song", "Album"]),
    ])
    func omitsMissingCredits(artist: String?, album: String?, header: [String]) throws {
        let page = try PreviewPage(LyricsPreviewDocument(title: "Song", artist: artist, album: album, lines: []))

        #expect(try page.texts(at: "//header/*") == header)
    }

    @Test("a line without a translation has no empty one")
    func omitsMissingTranslations() throws {
        let page = try PreviewPage(LyricsPreviewDocument(title: "Song", lines: [Line(timestamp: "00:01", text: "Line")]))

        #expect(try page.texts(at: "//main/div/*") == ["00:01", "Line"])
    }

    @Test("text without times has no column for them")
    func omitsTheTimeColumn() throws {
        let page = try PreviewPage(LyricsPreviewDocument(title: "Song", lines: [Line(text: "First"), Line(text: "Second")]))

        #expect(try page.count(of: "//time") == 0)
        #expect(try page.texts(at: "//main/@class") == ["untimed"])
    }

    @Test("every piece of text from the file runs the way its language is written")
    func followsEachTextsDirection() throws {
        let page = try PreviewPage(LyricsPreviewDocument(
            title: "أغنية",
            artist: "Artist",
            lines: [Line(timestamp: "00:01", text: "شلومو", translation: "Shlomo")]
        ))

        #expect(try page.count(of: "//h1[@dir='auto'] | //p[@dir='auto']") == 4)
        #expect(try page.count(of: "//p[not(@dir='auto')]") == 0)
    }

    @Test("the page follows the light and dark appearance and loads nothing from outside")
    func followsTheAppearanceOnItsOwn() throws {
        let page = try PreviewPage(LyricsPreviewDocument(title: "Song", lines: [Line(timestamp: "00:01", text: "Line")]))
        let styleSheet = try #require(page.texts(at: "/html/head/style").first)

        #expect(styleSheet.contains("color-scheme: light dark"))
        #expect(!styleSheet.contains("url("))
        #expect(try page.count(of: "//@src | //@href") == 0)
    }
}
