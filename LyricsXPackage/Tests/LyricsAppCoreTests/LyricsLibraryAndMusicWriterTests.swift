import Dependencies
import Foundation
import LyricsAppCore
import LyricsFoundation
import LyricsSettings
import Testing

@Suite("LyricsLibraryRepository & MusicLyricsWriter")
struct LyricsLibraryAndMusicWriterTests {
    @Test("parseImportedLyrics parses LRC content and TTML by extension or tag prefix")
    func parseImportedLyricsSupportsLRCAndTTML() throws {
        let parsedLRC = try LyricsLibraryRepository.parseImportedLyrics("[00:01.00]Hello world")
        #expect(parsedLRC.lines.count == 1)
        #expect(parsedLRC.lines[0].content == "Hello world")

        let ttmlContent = """
        <tt xmlns="http://www.w3.org/ns/ttml">
          <body><div><p begin="00:00:01.000" end="00:00:03.000">TTML Line</p></div></body>
        </tt>
        """
        let byExtension = try LyricsLibraryRepository.parseImportedLyrics(ttmlContent, filePath: "/tmp/sample.ttml")
        #expect(byExtension.lines.first?.content == "TTML Line")

        let byPrefix = try LyricsLibraryRepository.parseImportedLyrics("  " + ttmlContent, filePath: nil)
        #expect(byPrefix.lines.first?.content == "TTML Line")
    }

    @Test("parseImportedLyrics throws with the configured error domain for unparseable text")
    func parseImportedLyricsRejectsInvalidContent() {
        let customConfiguration = LyricsAppConfiguration(
            bundleIdentifier: "test.domain.LyricsX",
            groupIdentifier: "test.group",
            sharedSuiteName: "test.suite",
            helperIdentifier: "test.helper",
            errorDomain: "test.domain.LyricsX"
        )
        withDependencies {
            $0.lyricsAppConfiguration = customConfiguration
        } operation: {
            do {
                _ = try LyricsLibraryRepository.parseImportedLyrics(
                    "plain text without timestamps",
                    filePath: nil
                )
                Issue.record("Expected invalid lyrics text to throw")
            } catch let error as NSError {
                #expect(error.domain == "test.domain.LyricsX")
            }
        }
    }

    @Test("formattedMusicLyricsContent collapses excessive blank lines and applies injected converter")
    func musicLyricsFormattingCollapsesNewlinesAndAppliesConverter() throws {
        let lyrics = try #require(Lyrics("""
        [00:01.00]Line One
        [00:02.00]
        [00:03.00]
        [00:04.00]
        [00:05.00]Line Two
        """))

        let rendered = MusicLyricsWriter.formattedMusicLyricsContent(
            for: lyrics,
            convertToPlainLRC: false,
            includeTranslation: false,
            convertChineseText: { $0.uppercased() }
        )
        #expect(rendered == "LINE ONE\n\nLINE TWO")
    }

    @Test("formattedMusicLyricsContent emits legacy LRC for plain LRC mode and appends newline translations otherwise")
    func musicLyricsPlainLRCAndTranslationModes() throws {
        let snapshot = SettingsSnapshot()
        try withDependencies {
            $0.settingsSnapshot = SettingsSnapshotReader(snapshot)
        } operation: {
            let lyrics = try #require(Lyrics("""
            [00:01.00]Hello
            [00:01.00][tr:zh-Hans]你好
            """))
            let plainLRC = MusicLyricsWriter.formattedMusicLyricsContent(
                for: lyrics,
                convertToPlainLRC: true,
                includeTranslation: true,
                convertChineseText: { $0.uppercased() }
            )
            #expect(plainLRC == lyrics.legacyDescription.uppercased())
            #expect(!plainLRC.contains("\n"))

            let withTranslation = MusicLyricsWriter.formattedMusicLyricsContent(
                for: lyrics,
                convertToPlainLRC: false,
                includeTranslation: true,
                convertChineseText: { $0 }
            )
            #expect(withTranslation == "Hello\n你好")
        }
    }
}
