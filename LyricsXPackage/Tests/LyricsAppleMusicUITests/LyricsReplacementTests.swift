import AppKit
import LyricsKit
import Testing
@testable import LyricsAppleMusicUI

/// Other lyrics for the playing song can show the very same lines with fewer
/// hidden ones before them — a copy without the credits, say. The rows were
/// kept then, still numbered by the lyrics before, so the wrong line lit up,
/// and the last line's number could lie past the end of the new lyrics.
@MainActor
struct LyricsReplacementTests {
    private static func makeLyricsWithHiddenCredits() throws -> Lyrics {
        let lyrics = try #require(Lyrics("[00:00.000]作词：某人\n[00:10.000]First line\n[00:20.000]Last line"))
        lyrics.lines[0].enabled = false
        return lyrics
    }

    private static func makeLyricsWithoutCredits() throws -> Lyrics {
        try #require(Lyrics("[00:10.000]First line\n[00:20.000]Last line"))
    }

    private static func makeContainer() -> AppleMusicLyrics.SyncedLyricsContainerView {
        AppleMusicLyrics.SyncedLyricsContainerView(frame: NSRect(x: 0, y: 0, width: 640, height: 800))
    }

    private static func highlightedContent(in container: AppleMusicLyrics.SyncedLyricsContainerView) -> String? {
        let scrollView = container.subviews.compactMap { $0 as? NSScrollView }.first
        return scrollView?.documentView?.subviews
            .compactMap { $0 as? AppleMusicLyrics.SyncedLyricsLineView }
            .first { $0.isHighlighted }?.line?.content
    }

    @Test(arguments: [(lineIndex: 0, content: "First line"), (lineIndex: 1, content: "Last line")])
    func theHighlightFollowsTheNewLyrics(sample: (lineIndex: Int, content: String)) throws {
        let container = Self.makeContainer()
        try container.update(
            lyrics: Self.makeLyricsWithHiddenCredits(), highlightedLineIndex: 1, mainFontSize: 30, translationFontSize: 16
        )
        #expect(Self.highlightedContent(in: container) == "First line")

        try container.update(
            lyrics: Self.makeLyricsWithoutCredits(), highlightedLineIndex: sample.lineIndex, mainFontSize: 30, translationFontSize: 16
        )
        #expect(Self.highlightedContent(in: container) == sample.content)
    }

    /// In a process of its own: an index past the end of an array traps.
    @Test func theLastLineOfTheNewLyricsHasADuration() async {
        await #expect(processExitsWith: .success) {
            try await MainActor.run {
                let container = Self.makeContainer()
                for lyrics in try [Self.makeLyricsWithHiddenCredits(), Self.makeLyricsWithoutCredits()] {
                    container.update(lyrics: lyrics, highlightedLineIndex: 1, mainFontSize: 30, translationFontSize: 16)
                }
                precondition(container.lineDuration(forOriginalIndex: 1) == 5)
            }
        }
    }
}
