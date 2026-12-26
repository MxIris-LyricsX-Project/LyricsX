import AppKit
import LyricsKit
import Testing
@testable import LyricsAppleMusicUI

/// Music knows every song's language from its TTML and never swells the words
/// of an Arabic, Hebrew, Chinese or Japanese one. Only Apple Music's lyrics
/// carry that language as a tag; Kugou's, QQ Music's and NetEase's do not, and
/// used to be treated as English.
struct SongLanguagePolicyTests {
    private static func language(of source: String) throws -> String? {
        try AppleMusicLyrics.SongLanguagePolicy.languageIdentifier(for: #require(Lyrics(source)))
    }

    private static func allowsSwelling(_ source: String) throws -> Bool {
        try AppleMusicLyrics.LyricsLanguageCapabilities.allowsAdditionalEmphasis(
            languageIdentifier: language(of: source)
        )
    }

    @Test func theLanguageTagDecides() throws {
        #expect(try Self.language(of: "[lang:en]\n[00:01.000]高中三年 我為什麼") == "en")
        #expect(try Self.language(of: "[lang:zh-Hant]\n[00:01.000]I told you I changed") == "zh-Hant")
    }

    @Test func anEmptyLanguageTagCountsAsNone() throws {
        #expect(try !Self.allowsSwelling("[lang:]\n[00:01.000]高中三年 我為什麼"))
    }

    @Test func untaggedChineseIsNotSwelled() throws {
        #expect(try !Self.allowsSwelling("[00:01.000]你能像金刚一样\n[00:02.000]自信满满的敲打胸脯"))
    }

    /// The app's own language recognition weighs the start of the text and took
    /// one Chinese song in twenty for English this way.
    @Test func anEnglishTitleLineDoesNotMakeAChineseSongEnglish() throws {
        #expect(try !Self.allowsSwelling("""
        [00:00.000]Always Online
        [00:20.000]变色的生活 任性的挑拨
        [00:24.000]疯狂的冒出了头
        [00:28.000]单方的守候 试探的温柔
        """))
    }

    @Test func untaggedJapaneseIsNotSwelled() throws {
        #expect(try !Self.allowsSwelling("[00:01.000]夢ならばどれほどよかったでしょう"))
        #expect(try !Self.allowsSwelling("[00:01.000]ヒラヒラとヒラヒラと"))
    }

    /// The long vowel mark and the repetition marks are letters of their own
    /// script to Unicode, but part of the kana and characters around them here.
    @Test(arguments: ["[00:01.000]あーあーあー", "[00:01.000]ラーラーラー la la", "[00:01.000]人々 時々 yeah"])
    func japaneseMarksCountAsJapanese(source: String) throws {
        #expect(try !Self.allowsSwelling(source))
    }

    @Test(arguments: ["[00:01.000]حبيبي يا نور العين", "[00:01.000]ירושלים של זהב"])
    func untaggedRightToLeftSongsAreNotSwelled(source: String) throws {
        #expect(try !Self.allowsSwelling(source))
    }

    @Test func untaggedEnglishStillSwells() throws {
        #expect(try Self.allowsSwelling("[00:01.000]I told you I changed, even when I knew I never could"))
    }

    @Test func aChineseCreditLineDoesNotMakeAnEnglishSongChinese() throws {
        #expect(try Self.allowsSwelling("""
        [00:00.000]作词 : 贾斯汀
        [00:10.000]I do the same thing I told you that I never would
        [00:14.000]I told you I changed, even when I knew I never could
        """))
    }

    @Test func untaggedKoreanStillSwells() throws {
        #expect(try Self.allowsSwelling("[00:01.000]너무 너무 멋져 눈이 눈이 부셔"))
    }

    /// The translation is not what is sung.
    @Test func translationsDoNotCount() throws {
        #expect(try Self.allowsSwelling("""
        [00:01.000]You can be the best
        [00:01.000][tr:zh-Hans]你能做到最好你能做到最好你能做到最好
        """))
    }

    @Test func lyricsWithoutLettersHaveNoKnownLanguage() throws {
        #expect(try Self.language(of: "[00:01.000]123 …") == nil)
    }

    /// The whole way through the panel: a held Kugou syllable, no language tag.
    @MainActor
    @Test(arguments: [
        (source: "[00:01.000]我愛你\n[00:01.000][tt]<0,0><200,1><400,2><2400>", swells: false),
        (source: "[00:01.000]I stay\n[00:01.000][tt]<0,0><300,2><1761>", swells: true),
    ])
    func aHeldSyllableInThePanelFollowsTheSongsLanguage(source: String, swells: Bool) throws {
        let container = AppleMusicLyrics.SyncedLyricsContainerView(frame: NSRect(x: 0, y: 0, width: 640, height: 800))
        try container.update(
            lyrics: #require(Lyrics(source)),
            highlightedLineIndex: 0,
            mainFontSize: 28,
            translationFontSize: 16
        )
        container.layoutSubtreeIfNeeded()
        let rowView = try #require(Self.firstRow(in: container))
        let elapsedTime = 0.5
        rowView.updateKaraoke(elapsedTime: elapsedTime, lineDuration: 2.4, mode: .characterLevel, isPlaying: true)
        let glow = Self.layers(under: rowView.contentLayer).map(\.shadowOpacity).max() ?? 0
        #expect((glow > 0) == swells, "glow \(glow)")
    }

    @MainActor
    private static func firstRow(in view: NSView) -> AppleMusicLyrics.SyncedLyricsLineView? {
        if let rowView = view as? AppleMusicLyrics.SyncedLyricsLineView {
            return rowView
        }
        return view.subviews.lazy.compactMap(firstRow(in:)).first
    }

    private static func layers(under layer: CALayer) -> [CALayer] {
        let children = (layer.sublayers ?? []) + [layer.mask].compactMap(\.self)
        return [layer] + children.flatMap(layers(under:))
    }
}
