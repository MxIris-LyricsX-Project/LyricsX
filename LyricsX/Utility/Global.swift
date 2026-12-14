import AppKit
import Combine
import GenericID
import LyricsXFoundation
import LyricsXSettings
import MusicPlayer

let fontNameFallbackCountMax = 1
// 7 days. after this period of time since the app built, the app is not considered as "in review".
let masReviewPeriodLimit: TimeInterval = 60 * 60 * 24 * 7

// NOTE: to build your own product, you need to replace the team identifier to yours
// and do the same thing in LyricsXHelper
#if DEBUG
let lyricsXGroupIdentifier = "D5Q73692VW.group.dev.JH.LyricsX"
let lyricsXSharedSuiteName = "dev.JH.LyricsX.shared"
let lyricsXHelperIdentifier = "dev.JH.LyricsXHelper"
let lyricsXErrorDomain = "dev.JH.LyricsX"
#else
let lyricsXGroupIdentifier = "D5Q73692VW.group.com.JH.LyricsX"
let lyricsXSharedSuiteName = "com.JH.LyricsX.shared"
let lyricsXHelperIdentifier = "com.JH.LyricsXHelper"
let lyricsXErrorDomain = "com.JH.LyricsX"
#endif

let crowdinProjectURL = URL(string: "https://crowdin.com/project/lyricsx")!

let defaults = UserDefaults.standard
// Two distinct shared channels, deliberately kept separate:
//
// 1. `sharedDefaults` — shared between the app and the (non-sandboxed)
//    LyricsXHelper via a plain preferences suite at
//    ~/Library/Preferences/<suite>.plist. Deliberately NOT an App Group
//    container: a non-sandboxed process can't read App Group preferences
//    through cfprefsd ("kCFPreferencesAnyUser ... only allowed for System
//    Containers"); a plain suite works for both processes.
//
// 2. `lyricsXGroupIdentifier` — the App Group container shared with the
//    sandboxed LyricsXWidget extension (via WidgetDataStore). A sandboxed
//    extension can only share with the host app through an App Group, so the
//    widget channel must stay on the App Group even though the helper can't.
let groupDefaults = UserDefaults(suiteName: lyricsXGroupIdentifier)!
let sharedDefaults = UserDefaults(suiteName: lyricsXSharedSuiteName)!
let defaultNC = NotificationCenter.default
let workspaceNC = NSWorkspace.shared.notificationCenter
let selectedPlayer = MusicPlayers.Selected.shared

let isInSandbox = ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] != nil
let isFromMacAppStore = (try? Bundle.main.appStoreReceiptURL?.checkResourceIsReachable()) == true

extension DispatchQueue {
    private static let lyricsDisplayKey = DispatchSpecificKey<Bool>()
    static let lyricsDisplay: DispatchQueue = {
        let queue = DispatchQueue(label: "LyricsDisplay")
        queue.setSpecific(key: lyricsDisplayKey, value: true)
        return queue
    }()

    static var isOnLyricsDisplay: Bool {
        return DispatchQueue.getSpecific(key: lyricsDisplayKey) == true
    }
}

func performOnLyricsDisplayQueue<T>(_ action: () throws -> T) rethrows -> T {
    if DispatchQueue.isOnLyricsDisplay {
        return try action()
    }
    return try DispatchQueue.lyricsDisplay.sync(execute: action)
}

extension CAMediaTimingFunction {
    static let mystery = CAMediaTimingFunction(controlPoints: 0.2, 0.1, 0.2, 1)
    static let swiftOut = CAMediaTimingFunction(controlPoints: 0.4, 0.0, 0.2, 1)
}

func log(_ message: @autoclosure () -> String, file: String = #file, line: UInt = #line) {
    let fileName = (file as NSString).lastPathComponent
    // Adding prefix to distinguish from ton of AppleEvent error log.
    NSLog("CustomLog:\(fileName):\(line): \(message())")
}

// MARK: - Identifier

extension NSUserInterfaceItemIdentifier {
//    static let WriteToiTunes = NSUserInterfaceItemIdentifier("MainMenu.WriteToiTunes")
//    static let SearchLyrics = NSUserInterfaceItemIdentifier("MainMenu.SearchLyrics")
//    static let LyricsMenu = NSUserInterfaceItemIdentifier("MainMenu.Lyrics")

    static let searchResultColumnTitle = NSUserInterfaceItemIdentifier("SearchResult.TableColumn.Title")
    static let searchResultColumnArtist = NSUserInterfaceItemIdentifier("SearchResult.TableColumn.Artist")
    static let searchResultColumnSource = NSUserInterfaceItemIdentifier("SearchResult.TableColumn.Source")
    static let searchResultColumnQuality = NSUserInterfaceItemIdentifier("SearchResult.TableColumn.Quality")
    /// The split layout's single column: title, artist, source and score in one two-line row.
    static let searchResultColumnSummary = NSUserInterfaceItemIdentifier("SearchResult.TableColumn.Summary")
}

extension NSStoryboard.SceneIdentifier {
    static let desktopLyricsWindow = NSStoryboard.SceneIdentifier("DesktopLyricsWindow")
    static let lyricsHUDAccessory = NSStoryboard.SceneIdentifier("LyricsHUDAccessory")
}

// MARK: - User Defaults

extension UserDefaults.DefaultsKeys {
    static let notifiedUpdateVersion = Key<String?>("NotifiedUpdateVersion")
    // Opt-in to Sparkle's "beta" channel. When true, the updater accepts
    // appcast items tagged <sparkle:channel>beta</sparkle:channel> in addition
    // to untagged (stable) items. When false, only untagged items are eligible.
    static let receiveBetaUpdates = Key<Bool>("ReceiveBetaUpdates")
    static let noSearchingTrackIds = Key<[String]>("NoSearchingTrackIds")
    static let noSearchingAlbumNames = Key<[String]>("NoSearchingAlbumNames")

    // Menu
    static let desktopLyricsEnabled = Key<Bool>("DesktopLyricsEnabled")
    static let menuBarLyricsEnabled = Key<Bool>("MenuBarLyricsEnabled")
    static let touchBarLyricsEnabled = Key<Bool>("TouchBarLyricsEnabled")
    static let menuBarPlaybackControlsEnabled = Key<Bool>("MenuBarPlaybackControlsEnabled")
    /// While paused, the menu bar shows its placeholder instead of the line.
    /// The menu bar's own switch: `disableLyricsWhenPaused` sits with the
    /// desktop lyrics and is on by default, and following it showed the
    /// placeholder on every pause for everyone who had never touched it.
    static let menuBarHidesLyricsWhenPaused = Key<Bool>("MenuBarHidesLyricsWhenPaused")
    /// The menu bar line draws its sung part in the accent colour as the line
    /// is sung, for lines with inline time tags, on macOS 26 and later. Off
    /// by default: every step of the progress costs a replicant snapshot of
    /// the status item, as scrolling does.
    static let menuBarKaraokeProgressEnabled = Key<Bool>("MenuBarKaraokeProgressEnabled")
    /// The colour the menu bar's karaoke progress draws the sung part in.
    /// Absent — the default, and what "Use Accent Color" goes back to — is
    /// the system accent colour, which follows System Settings; so it has
    /// no registered default.
    static let menuBarKaraokeProgressColor = Key<NSColor>("MenuBarKaraokeProgressColor", transformer: .keyedArchive)
    /// Hidden, for comparing scroll smoothness against CPU by eye: the most
    /// frames a second a long menu bar lyric, or its karaoke progress, moves
    /// at on macOS 26 and later.
    /// Zero or absent means `MenuBarMarqueeLabel`'s default, 60; anything
    /// above the display's refresh rate simply follows the display. Read at
    /// runtime, so `defaults write` takes effect on the next frame.
    static let menuBarLyricsScrollFramesPerSecond = Key<Int>("MenuBarLyricsScrollFramesPerSecond")

    // General
    static let preferredPlayerIndex = Key<Int>("PreferredPlayerIndex")
    static let launchAndQuitWithPlayer = Key<Bool>("LaunchAndQuitWithPlayer")

    static let lyricsSavingPathPopUpIndex = Key<Int>("LyricsSavingPathPopUpIndex")
    static let lyricsCustomSavingPathBookmark = Key<Data?>("LyricsCustomSavingPathBookmark")
    static let loadLyricsBesideTrack = Key<Bool>("LoadLyricsBesideTrack")
    static let writeBackToLyricsBesideTrack = Key<Bool>("WriteBackToLyricsBesideTrack")
    /// Skip the lyrics LyricsX saved for itself and search afresh every time.
    /// Only that library is skipped — embedded lyrics, files sitting beside the
    /// track and hand-picked selections are the user's, not a cache.
    static let ignoreCachedLyricsLibrary = Key<Bool>("IgnoreCachedLyricsLibrary")
    /// Track id -> the lyrics file the user picked by hand, encoded by
    /// `LyricsSelectionOverrideTable`. Consulted before every automatic lookup
    /// so a manual pick is not undone by an embedded or beside-track file.
    static let lyricsSelectionOverrides = Key<[String: String]>("LyricsSelectionOverrides")
    /// Track id -> a fingerprint of the lyrics LyricsX last wrote into Music
    /// for that track, encoded by `MusicLyricsWriteRecord`. Automatic writing
    /// only replaces what this says LyricsX wrote, so the user's own lyrics in
    /// Music are left alone.
    static let lyricsWrittenToMusic = Key<[String: String]>("LyricsWrittenToMusic")

    static let selectedLanguage = Key<String?>("SelectedLanguage")

    static let strictSearchEnabled = Key<Bool>("StrictSearchEnabled")
    static let stripSearchTitleBracketsEnabled = Key<Bool>("StripSearchTitleBracketsEnabled")
    static let preferBilingualLyrics = Key<Bool>("PreferBilingualLyrics")
    static let chineseConversionIndex = Key<Int>("ChineseConversionIndex")

    static let combinedMenubarLyrics = Key<Bool>("CombinedMenubarLyrics")

    static let hideLyricsWhenMousePassingBy = Key<Bool>("HideLyricsWhenMousePassingBy")
    static let disableLyricsWhenPaused = Key<Bool>("DisableLyricsWhenPaused")
    static let disableLyricsWhenSreenShot = Key<Bool>("DisableLyricsWhenSreenShot")

    static let hideMenuBarItems = Key<Bool>("HideMenuBarItems")

    // Display
    static let desktopLyricsOneLineMode = Key<Bool>("DesktopLyricsOneLineMode")
    static let desktopLyricsVerticalMode = Key<Bool>("DesktopLyricsVerticalMode")
    static let desktopLyricsDraggable = Key<Bool>("DesktopLyricsDraggable")

    static let desktopLyricsXPositionFactor = Key<CGFloat>("DesktopLyricsXPositionFactor")
    static let desktopLyricsYPositionFactor = Key<CGFloat>("DesktopLyricsYPositionFactor")

    static let desktopLyricsEnableFurigana = Key<Bool>("DesktopLyricsEnableFurigana")
    static let desktopLyricsUseSourceKana = Key<Bool>("DesktopLyricsUseSourceKana")
    static let desktopLyricsEnableRomajin = Key<Bool>("DesktopLyricsEnableRomajin")

    static let desktopLyricsFontName = Key<String>("DesktopLyricsFontName")
    static let desktopLyricsFontSize = Key<Int>("DesktopLyricsFontSize")
    static let desktopLyricsFontNameFallback = Key<[String]>("DesktopLyricsFontNameFallback")

    static let desktopLyricsColor = Key<NSColor>("DesktopLyricsColor", transformer: .keyedArchive)
    static let desktopLyricsProgressColor = Key<NSColor>("DesktopLyricsProgressColor", transformer: .keyedArchive)
    static let desktopLyricsShadowColor = Key<NSColor>("DesktopLyricsShadowColor", transformer: .keyedArchive)
    static let desktopLyricsBackgroundColor = Key<NSColor>("DesktopLyricsBackgroundColor", transformer: .keyedArchive)

    static let lyricsWindowFontName = Key<String>("LyricsWindowFontName")
    static let lyricsWindowFontSize = Key<Int>("LyricsWindowFontSize")
    static let lyricsWindowFontNameFallback = Key<[String]>("LyricsWindowFontNameFallback")

    static let lyricsWindowTextColor = Key<NSColor>("LyricsWindowTextColor", transformer: .keyedArchive)
    static let lyricsWindowHighlightColor = Key<NSColor>("LyricsWindowHighlightColor", transformer: .keyedArchive)

    // Shortcut
    // Where MASShortcut kept the global shortcuts, each an NSKeyedArchiver
    // archive of a `MASShortcut` (key code and Cocoa modifier flags). Nothing
    // reads or writes them since the move to KeyboardShortcuts, which keeps its
    // own `KeyboardShortcuts_…` keys (see `KeyboardShortcutNames.swift`). They
    // stay so a downgraded build still finds the shortcuts it knew; the user's
    // shortcuts are not carried over.
    static let shortcutToggleMenuBarLyrics = Key<Data?>("ShortcutToggleMenuBarLyrics")
    static let shortcutToggleKaraokeLyrics = Key<Data?>("ShortcutToggleKaraokeLyrics")
    static let shortcutShowLyricsWindow = Key<Data?>("ShortcutShowLyricsWindow")
    static let shortcutOffsetIncrease = Key<Data?>("ShortcutOffsetIncrease")
    static let shortcutOffsetDecrease = Key<Data?>("ShortcutOffsetDecrease")
    static let shortcutWriteToiTunes = Key<Data?>("ShortcutWriteToiTunes")
    static let shortcutSearchLyrics = Key<Data?>("ShortcutSearchLyrics")
    static let shortcutWrongLyrics = Key<Data?>("ShortcutWrongLyrics")
    static let shortcutNextLyricsCandidate = Key<Data?>("ShortcutNextLyricsCandidate")
    static let shortcutTogglePreferences = Key<Data?>("ShortcutTogglePreferences")

    // Filter
    static let lyricsFilterEnabled = Key<Bool>("LyricsFilterEnabled")
    static let lyricsFilterKeys = Key<[String]>("LyricsFilterKeys")

    // Lab
    static let useSystemWideNowPlaying = Key<Bool>("UseSystemWideNowPlaying")
    static let systemWideNowPlayingAppList = Key<[String]>("SystemWideNowPlayingAppList")

    static let writeiTunesWithTranslation = Key<Bool>("WriteiTunesWithTranslation")
    static let writeToiTunesAutomatically = Key<Bool>("WriteToiTunesAutomatically")
    static let writeiTunesConvertToPlainLRC = Key<Bool>("WriteiTunesConvertToPlainLRC")
    static let preferredLyricsTranslationLanguage = Key<String?>("PreferredLyricsTranslationLanguage")
    /// A `LyricsTranslationEngine` raw value. Absent until an engine is
    /// chosen; `LyricsTranslationEnginePolicy` falls back to the AI switch.
    static let lyricsTranslationEngine = Key<String?>("LyricsTranslationEngine")
    /// Superseded by `lyricsTranslationEngine`, and kept in step with it for
    /// builds from before the engine choice.
    static let aiLyricsTranslationEnabled = Key<Bool>("AILyricsTranslationEnabled")
    static let aiLyricsTranslationEndpoint = Key<String>("AILyricsTranslationEndpoint")
    static let aiLyricsTranslationModel = Key<String>("AILyricsTranslationModel")
    static let aiLyricsTranslationPrompt = Key<String>("AILyricsTranslationPrompt")
    // The two below are shared by both engines. Their stored names date from
    // when AI translation was the only one, and are kept so no value is lost.
    static let lyricsTranslationTargetLanguage = Key<String>("AILyricsTranslationTargetLanguage")
    static let lyricsTranslationStatus = Key<String>("AILyricsTranslationStatus")

    static let globalLyricsOffset = Key<Int>("GlobalLyricsOffset")
    /// `PlaybackRouteLyricsOffsets.storedData`: the offsets set per player and
    /// output device, added on top of the global offset.
    static let playbackRouteLyricsOffsets = Key<Data?>("PlaybackRouteLyricsOffsets")

    /// Where the Musixmatch token sat in plain text before it moved to the
    /// Keychain. Only `LyricsSourceTokenStore` reads it, to move a token still here.
    static let musixmatchToken = Key<String?>("MusixmatchToken")

    //
    static let isInMASReview = Key<Bool?>("isInMASReview")

    static let launchHelperTime = Key<Date?>("launchHelperTime")

    static let appleLanguages = Key<[String]>("AppleLanguages")

    static let isShowLyricsHUD = Key<Bool>("isShowLyricsHUD")

    static let useAppleMusicLyricsWindow = Key<Bool>("UseAppleMusicLyricsWindow")
    static let appleMusicLyricsBackgroundMode = Key<Int>("AppleMusicLyricsBackgroundMode")
    static let appleMusicLyricsWindowPinned = Key<Bool>("AppleMusicLyricsWindowPinned")

    /// A `LyricsSearchPanelLayout` raw value, read and written through that
    /// type; picked in the Lab pane. The Search Lyrics panel follows a change
    /// at once.
    static let lyricsSearchPanelLayout = Key<String?>(LyricsSearchPanelLayout.userDefaultsKey)

    // Source Priority
    /// Superseded by `lyricsSourceOrderingMode`, which `UserDefaultsMigrator`
    /// seeds from it once. Kept readable so downgrading to an older build still
    /// finds the user's setting.
    static let lyricsSourcePriorityEnabled = Key<Bool>("LyricsSourcePriorityEnabled")
    /// A `LyricsSourceOrderingMode` raw value.
    static let lyricsSourceOrderingMode = Key<Int>("LyricsSourceOrderingMode")
    static let lyricsSourcePriorityOrder = Key<[String]>("LyricsSourcePriorityOrder")
    /// The `LyricsProviders.ServiceID` raw values of the sources switched off
    /// on the Source pane; read through `LyricsSourceSwitches`. Empty — the
    /// default — means every source is on.
    static let disabledLyricsSources = Key<[String]>("DisabledLyricsSources")
    static let lyricsPriorityWindow = Key<Double>("LyricsPriorityWindow")

    // Artwork-similarity reranking: when on, candidates whose cover art looks
    // like the currently playing track's artwork get a quality bonus, so the
    // right version surfaces above same-title peers from other artists.
    static let artworkSimilarityBoostEnabled = Key<Bool>("ArtworkSimilarityBoostEnabled")

    // Player-source reranking: when on, candidates from the lyrics source of
    // the app the track plays in (QQ Music's lyrics while QQ Music plays) get
    // `PlayerLyricsSourcePolicy.matchBonus`. On by default (UserDefaults.plist).
    static let playerLyricsSourceBoostEnabled = Key<Bool>("PlayerLyricsSourceBoostEnabled")

    // The Apple Music-style panel stretches the cover to roughly 1400 pixels in
    // full screen, well past the thumbnail a player publishes. When on, a
    // higher-resolution copy of the same cover is looked up on the network and
    // swapped in — see `HighResolutionArtworkService`.
    static let highResolutionPanelArtworkEnabled = Key<Bool>("HighResolutionPanelArtworkEnabled")

    // Apple Music Route B — recover a track's native-script name via the
    // Apple Music catalog so the third-party providers can match it.
    static let appleMusicNameRecoveryEnabled = Key<Bool>("AppleMusicNameRecoveryEnabled")

    // Apple Music Route A — official syllable-lyrics, fetched via the
    // amp-api `music.api.music()` from a `WKWebView` signed in with the
    // user's `media-user-token`. The token is pasted by the user (it
    // cannot be obtained programmatically without MusicKit Capability +
    // user consent, which Route A's endpoint does not honor).
    //
    // When empty, the Apple Music provider is not registered.
    /// Where the Apple Music token sat in plain text before it moved to the
    /// Keychain. Only `LyricsSourceTokenStore` reads it, to move a token still here.
    static let appleMusicMediaUserToken = Key<String?>("AppleMusicMediaUserToken")

    // Storefront override (2-letter country code, e.g. "cn", "us", "jp").
    // When empty, auto-detected via `/v1/me/storefront`.
    static let appleMusicStorefront = Key<String?>("AppleMusicStorefront")

    // Language override for TTML translations (e.g. "zh-Hans", "ja-JP").
    // When empty, uses `Locale.preferredLanguages[0]`.
    static let appleMusicLanguage = Key<String?>("AppleMusicLanguage")
}

// MARK: - Lyrics Priority

private let artworkMatchBonusKey = Lyrics.Metadata.Key("LyricsX.ArtworkMatchBonus")
private let isFromPlayerLyricsSourceKey = Lyrics.Metadata.Key("LyricsX.IsFromPlayerLyricsSource")
private let arrivedAfterPriorityWindowKey = Lyrics.Metadata.Key("LyricsX.ArrivedAfterPriorityWindow")

extension Lyrics {
    var artworkMatchBonus: Double {
        get { (metadata.data[artworkMatchBonusKey] as? Double) ?? 0 }
        set { metadata.data[artworkMatchBonusKey] = newValue }
    }

    /// Set on results that reached us after the priority window closed. They
    /// are perfectly good candidates — the user can switch onto them by hand —
    /// but they must never take the screen on their own, because by then the
    /// user has been reading the displayed lyrics for seconds.
    ///
    /// Carried on the lyrics rather than passed as an argument because the
    /// artwork-similarity score lands asynchronously, long after the arrival
    /// that would have supplied such an argument.
    var arrivedAfterPriorityWindow: Bool {
        get { (metadata.data[arrivedAfterPriorityWindowKey] as? Bool) ?? false }
        set { metadata.data[arrivedAfterPriorityWindowKey] = newValue }
    }

    /// Whether these lyrics came from the lyrics source of the app their track
    /// was playing in when they arrived. Set once, on arrival, by
    /// `markPlayerLyricsSource(playerBundleIdentifier:)`.
    ///
    /// What is kept is the fact rather than the bonus it earns, so the bonus
    /// can change without touching lyrics already marked. Kept on the lyrics,
    /// rather than worked out from the player whenever two candidates are
    /// compared, because the system-wide now-playing player follows whichever
    /// app plays last: a comparison that read the player could rank the same
    /// pool two ways, and the pool's ordered insertion relies on one ranking.
    var isFromPlayerLyricsSource: Bool {
        (metadata.data[isFromPlayerLyricsSourceKey] as? Bool) ?? false
    }

    /// Records whether these lyrics come from the lyrics source of the app
    /// with `playerBundleIdentifier`.
    ///
    /// Call where search results come in, before they go into the candidate
    /// pool or the search panel's list: nothing reads them yet, so the write
    /// needs no hop to `DispatchQueue.lyricsDisplay`.
    func markPlayerLyricsSource(playerBundleIdentifier: String?) {
        metadata.data[isFromPlayerLyricsSourceKey] = PlayerLyricsSourcePolicy.lyricsService(
            metadata.service,
            belongsToPlayerWithBundleIdentifier: playerBundleIdentifier
        )
    }

    /// Works out `quality` now, before anything can show these lyrics.
    ///
    /// LyricsKit caches the score in `metadata` the first time `quality` is
    /// read, so that first read is a write. The lyrics on screen are read on
    /// `DispatchQueue.lyricsDisplay` (the desktop lyrics, the widget's
    /// snapshot) while candidates are ranked on the main thread, so lyrics
    /// first scored once they were on screen had their metadata rewritten
    /// under a reader: picking a file from the Local Lyrics submenu crashed
    /// about one time in ten. Call this wherever lyrics come in — read from a
    /// file, imported, found by a search — after the last change that feeds
    /// the score and before they go on screen or into the candidate pool.
    func cacheQualityBeforeDisplay() {
        _ = quality
    }
}

// The ranking below runs on the main thread, but these are free functions
// that are not isolated to the main actor, so they read the snapshot.

var lyricsSourceOrderingMode: LyricsSourceOrderingMode {
    @Dependency(\.settingsSnapshot) var settingsSnapshot
    return LyricsSourceOrderingMode(storedRawValue: settingsSnapshot.current.lyricsSources.lyricsSourceOrderingMode)
}

func lyricsHasHigherPriority(_ new: Lyrics, over existing: Lyrics) -> Bool {
    let mode = lyricsSourceOrderingMode
    // Resolving a source index means lowercasing the whole preference list, so
    // skip it in the one mode that never looks at it. Equal indices make every
    // source-based test fall through to quality, which is what that mode wants.
    let newSourceIndex: Int
    let existingSourceIndex: Int
    if mode.usesSourcePriorityOrder {
        @Dependency(\.settingsSnapshot) var settingsSnapshot
        let normalizedOrder = settingsSnapshot.current.lyricsSources.lyricsSourcePriorityOrder.map { $0.lowercased() }
        newSourceIndex = sourcePriorityIndex(of: new, in: normalizedOrder)
        existingSourceIndex = sourcePriorityIndex(of: existing, in: normalizedOrder)
    } else {
        newSourceIndex = LyricsSourceOrderingPolicy.unlistedSourceIndex
        existingSourceIndex = LyricsSourceOrderingPolicy.unlistedSourceIndex
    }

    return LyricsSourceOrderingPolicy.hasHigherPriority(
        candidateQuality: effectiveQuality(new),
        candidateSourceIndex: newSourceIndex,
        comparedToQuality: effectiveQuality(existing),
        comparedToSourceIndex: existingSourceIndex,
        mode: mode
    )
}

private func sourcePriorityIndex(of lyrics: Lyrics, in normalizedOrder: [String]) -> Int {
    let source = (lyrics.metadata.service ?? "").lowercased()
    return normalizedOrder.firstIndex(of: source) ?? LyricsSourceOrderingPolicy.unlistedSourceIndex
}

// Internal rather than private because the search panel shows this number in
// its Score column, and it has to show the same one the ordering compares.
func effectiveQuality(_ lyrics: Lyrics) -> Double {
    // Normalise here rather than leaning on the policy's own guard: NaN would
    // poison the sum, and the policy would then discard the bonuses along
    // with it.
    let quality = lyrics.quality.isFinite ? lyrics.quality : 0
    return quality + effectiveArtworkBonus(lyrics) + effectivePlayerLyricsSourceBonus(lyrics)
}

func effectiveArtworkBonus(_ lyrics: Lyrics) -> Double {
    @Dependency(\.settingsSnapshot) var settingsSnapshot
    guard settingsSnapshot.current.lyricsSources.artworkSimilarityBoostEnabled else { return 0 }
    return lyrics.artworkMatchBonus
}

func effectivePlayerLyricsSourceBonus(_ lyrics: Lyrics) -> Double {
    @Dependency(\.settingsSnapshot) var settingsSnapshot
    guard settingsSnapshot.current.lyricsSources.playerLyricsSourceBoostEnabled, lyrics.isFromPlayerLyricsSource else { return 0 }
    return PlayerLyricsSourcePolicy.matchBonus
}

extension CGFloat: @retroactive DefaultConstructible {}
