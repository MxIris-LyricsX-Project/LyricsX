import AppKit
import MetaCodable

// One branch per settings page. Property names are the GenericID key names the
// app used for these preferences in `UserDefaults` (the key itself is the name
// with its first letter capitalised, except where a field says otherwise), so
// moving a call site over is a mechanical replacement.
//
// Every default is the value the app read before the move: the one
// `UserDefaults.plist` or `AppDelegate.registerUserDefaults()` registered then
// (neither registers these any more; the tests keep a copy of the plist), the
// read site's own fallback where it had one, and otherwise the value GenericID
// returned for a key nobody set (false, 0, "", [] or nil).
// `defaultsMatchWhatUserDefaultsReturnedBefore` holds them to that.

extension Settings {
    @Codable
    @MemberInit
    public struct General: Sendable, Equatable {
        @Default(0)
        public var preferredPlayerIndex: Int

        @Default(false)
        public var launchAndQuitWithPlayer: Bool

        @Default(0)
        public var lyricsSavingPathPopUpIndex: Int

        /// A security-scoped bookmark of the folder chosen for saving lyrics.
        @Default(nil as Data?)
        public var lyricsCustomSavingPathBookmark: Data?

        @Default(false)
        public var loadLyricsBesideTrack: Bool

        @Default(false)
        public var writeBackToLyricsBesideTrack: Bool

        /// Whether an offset set on lyrics embedded in Music is written into
        /// their line times when the track ends. A switch of its own, off by
        /// default: allowing LyricsX to rewrite a lyrics file is not allowing
        /// it to rewrite songs in the Music library. Added after the move from
        /// `UserDefaults`, so it has no key there.
        @Default(false)
        public var writeBackOffsetsToEmbeddedLyrics: Bool

        @Default(false)
        public var ignoreCachedLyricsLibrary: Bool

        @Default(false)
        public var strictSearchEnabled: Bool

        @Default(true)
        public var stripSearchTitleBracketsEnabled: Bool

        /// On when the system's first preferred language is Chinese or Cantonese.
        @Default(SettingsDefaultValues.preferBilingualLyrics)
        public var preferBilingualLyrics: Bool

        /// 2 (to Traditional Chinese) when the system's first preferred language
        /// is Traditional Chinese, otherwise 0 (no conversion).
        @Default(SettingsDefaultValues.chineseConversionIndex)
        public var chineseConversionIndex: Int

        @Default(false)
        public var hideMenuBarItems: Bool

        @Default(false)
        public var receiveBetaUpdates: Bool

        /// Milliseconds.
        @Default(0)
        public var globalLyricsOffset: Int

        /// Added after the move from `UserDefaults`, so it has no key there.
        @Default(SettingsWindowStyle.sidebar)
        public var settingsWindowStyle: SettingsWindowStyle

        public static let `default` = Self()
    }

    @Codable
    @MemberInit
    public struct DesktopLyrics: Sendable, Equatable {
        @Default(true)
        public var desktopLyricsEnabled: Bool

        @Default(false)
        public var desktopLyricsOneLineMode: Bool

        @Default(false)
        public var desktopLyricsVerticalMode: Bool

        @Default(false)
        public var desktopLyricsDraggable: Bool

        @Default(false)
        public var desktopLyricsEnableFurigana: Bool

        @Default(true)
        public var desktopLyricsUseSourceKana: Bool

        @Default(false)
        public var desktopLyricsEnableRomajin: Bool

        @Default("Optima-Regular")
        public var desktopLyricsFontName: String

        @Default(24)
        public var desktopLyricsFontSize: Int

        @Default([String]())
        public var desktopLyricsFontNameFallback: [String]

        @Default(SettingsDefaultValues.desktopLyricsColor)
        public var desktopLyricsColor: ArchivedColor

        @Default(SettingsDefaultValues.desktopLyricsProgressColor)
        public var desktopLyricsProgressColor: ArchivedColor

        @Default(SettingsDefaultValues.desktopLyricsShadowColor)
        public var desktopLyricsShadowColor: ArchivedColor

        @Default(SettingsDefaultValues.desktopLyricsBackgroundColor)
        public var desktopLyricsBackgroundColor: ArchivedColor

        @Default(true)
        public var hideLyricsWhenMousePassingBy: Bool

        @Default(true)
        public var disableLyricsWhenPaused: Bool

        /// The key's spelling ("Sreen") is the one every existing
        /// installation has stored, so it stays.
        @Default(true)
        public var disableLyricsWhenSreenShot: Bool

        public static let `default` = Self()

    }

    @Codable
    @MemberInit
    public struct LyricsWindow: Sendable, Equatable {
        @Default("Helvetica")
        public var lyricsWindowFontName: String

        /// `UserDefaults.plist` registers this as the string "13", which
        /// `UserDefaults.integer(forKey:)` read as 13.
        @Default(13)
        public var lyricsWindowFontSize: Int

        @Default(SettingsDefaultValues.lyricsWindowTextColor)
        public var lyricsWindowTextColor: ArchivedColor

        @Default(SettingsDefaultValues.lyricsWindowHighlightColor)
        public var lyricsWindowHighlightColor: ArchivedColor

        @Default(false)
        public var useAppleMusicLyricsWindow: Bool

        public static let `default` = Self()

    }

    @Codable
    @MemberInit
    public struct MenuBar: Sendable, Equatable {
        @Default(false)
        public var menuBarLyricsEnabled: Bool

        @Default(false)
        public var combinedMenubarLyrics: Bool

        @Default(true)
        public var menuBarPlaybackControlsEnabled: Bool

        @Default(false)
        public var menuBarHidesLyricsWhenPaused: Bool

        @Default(false)
        public var menuBarKaraokeProgressEnabled: Bool

        /// `nil` follows the system accent colour.
        @Default(nil as ArchivedColor?)
        public var menuBarKaraokeProgressColor: ArchivedColor?

        @Default(false)
        public var touchBarLyricsEnabled: Bool

        public static let `default` = Self()
    }

    @Codable
    @MemberInit
    public struct Filter: Sendable, Equatable {
        @Default(true)
        public var lyricsFilterEnabled: Bool

        /// Plain words, or regular expressions when they start with "/".
        @Default(SettingsDefaultValues.lyricsFilterKeys)
        public var lyricsFilterKeys: [String]

        public static let `default` = Self()

    }

    @Codable
    @MemberInit
    public struct LyricsSources: Sendable, Equatable {
        /// A `LyricsSourceOrderingMode` raw value; 0 is quality only.
        @Default(0)
        public var lyricsSourceOrderingMode: Int

        @Default(SettingsDefaultValues.lyricsSourcePriorityOrder)
        public var lyricsSourcePriorityOrder: [String]

        @Default([String]())
        public var disabledLyricsSources: [String]

        /// Seconds. Never registered; the one read site fell back to 5.
        @Default(5.0)
        public var lyricsPriorityWindow: Double

        @Default(false)
        public var artworkSimilarityBoostEnabled: Bool

        @Default(true)
        public var playerLyricsSourceBoostEnabled: Bool

        @Default(true)
        public var highResolutionPanelArtworkEnabled: Bool

        @Default(false)
        public var appleMusicNameRecoveryEnabled: Bool

        @Default(nil as String?)
        public var appleMusicStorefront: String?

        @Default(nil as String?)
        public var appleMusicLanguage: String?

        public static let `default` = Self()

    }

    @Codable
    @MemberInit
    public struct Translation: Sendable, Equatable {
        /// A `LyricsTranslationEngine` raw value; `nil` until the user picks
        /// one, and then the old AI switch decides.
        @Default(nil as String?)
        public var lyricsTranslationEngine: String?

        @Default(nil as String?)
        public var preferredLyricsTranslationLanguage: String?

        /// Stored under `AILyricsTranslationTargetLanguage` in `UserDefaults`.
        @Default("")
        public var lyricsTranslationTargetLanguage: String

        /// Stored under `AILyricsTranslationEndpoint` in `UserDefaults`.
        @Default("")
        public var aiLyricsTranslationEndpoint: String

        /// Stored under `AILyricsTranslationModel` in `UserDefaults`.
        @Default("")
        public var aiLyricsTranslationModel: String

        /// Stored under `AILyricsTranslationPrompt` in `UserDefaults`.
        @Default("")
        public var aiLyricsTranslationPrompt: String

        public static let `default` = Self()
    }

    @Codable
    @MemberInit
    public struct Lab: Sendable, Equatable {
        @Default(false)
        public var useSystemWideNowPlaying: Bool

        @Default([String]())
        public var systemWideNowPlayingAppList: [String]

        @Default(false)
        public var writeToiTunesAutomatically: Bool

        @Default(false)
        public var writeiTunesWithTranslation: Bool

        @Default(false)
        public var writeiTunesConvertToPlainLRC: Bool

        public static let `default` = Self()
    }
}

/// The defaults that are more than a literal. Kept out of the branches
/// because a branch's `@Default` cannot name the branch type itself (the macro
/// would resolve in a circle). `@usableFromInline` because the branches'
/// public memberwise initialisers use them as default arguments.
@usableFromInline
enum SettingsDefaultValues {
    /// The system's first preferred language, as `registerUserDefaults()` read it.
    static var systemPreferredLanguage: String {
        Locale.preferredLanguages.first ?? ""
    }

    @usableFromInline
    static var preferBilingualLyrics: Bool {
        prefersBilingualLyrics(preferredLanguage: systemPreferredLanguage)
    }

    @usableFromInline
    static var chineseConversionIndex: Int {
        chineseConversionIndex(preferredLanguage: systemPreferredLanguage)
    }

    /// Bilingual lyrics are preferred for a Chinese or Cantonese system language.
    static func prefersBilingualLyrics(preferredLanguage: String) -> Bool {
        preferredLanguage.hasPrefix("zh") || preferredLanguage.hasPrefix("yue")
    }

    /// 2 (convert to Traditional Chinese) for a Traditional Chinese system
    /// language, otherwise 0 (no conversion).
    static func chineseConversionIndex(preferredLanguage: String) -> Int {
        let isTraditionalChinese = prefersBilingualLyrics(preferredLanguage: preferredLanguage)
            && (preferredLanguage.contains("-Hant") || preferredLanguage.contains("-HK"))
        return isTraditionalChinese ? 2 : 0
    }

    // The colour literals `registerUserDefaults()` registered, as they were.
    @usableFromInline
    static let desktopLyricsColor = ArchivedColor(#colorLiteral(red: 1, green: 1, blue: 1, alpha: 1))
    @usableFromInline
    static let desktopLyricsProgressColor = ArchivedColor(#colorLiteral(red: 0.1985405816, green: 1, blue: 0.8664234302, alpha: 1))
    @usableFromInline
    static let desktopLyricsShadowColor = ArchivedColor(#colorLiteral(red: 0, green: 1, blue: 0.8333333333, alpha: 1))
    @usableFromInline
    static let desktopLyricsBackgroundColor = ArchivedColor(#colorLiteral(red: 0, green: 0, blue: 0, alpha: 0.6041579279))
    @usableFromInline
    static let lyricsWindowTextColor = ArchivedColor(#colorLiteral(red: 0.7540688515, green: 0.7540867925, blue: 0.7540771365, alpha: 1))
    @usableFromInline
    static let lyricsWindowHighlightColor = ArchivedColor(#colorLiteral(red: 0.8866666667, green: 1, blue: 0.8, alpha: 1))

    @usableFromInline
    static let lyricsFilterKeys = [
        "/(by|title|song|album|artist|singer|lyrics)\\s*[:：∶]",
        "/\\w+(\\.\\w+){2}",
        "/^\\s*//\\s*$",
        "/\\d{8}",
        "/^\\.$",
        "作詞",
        "作词",
        "作曲",
        "編曲",
        "编曲",
        "収録",
        "收录",
        "演唱",
        "歌手",
        "歌曲",
        "制作",
        "製作",
        "歌词",
        "歌詞",
        "翻譯",
        "翻译",
        "插曲",
        "插入歌",
        "主题歌",
        "主題歌",
        "片頭曲",
        "片头曲",
        "片尾曲",
        "SoundTrack",
        "アニメ",
    ]

    @usableFromInline
    static let lyricsSourcePriorityOrder = [
        "Kugou",
        "LRCLIB",
        "Musixmatch",
        "NetEase",
        "QQMusic",
        "Spotify",
    ]
}
