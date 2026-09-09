import AppKit
import Combine
import GenericID
import LyricsFoundation
import LyricsSettings
import MusicPlayer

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

// Only what stays in `UserDefaults`. The preferences the settings window and
// the status menu change live in `Settings` (LyricsSettings),
// stored in `Settings.json`; read them through `@Dependency(\.settings)` on
// the main thread and `@Dependency(\.settingsSnapshot)` anywhere else. Their
// old keys are not declared here, so nothing reads a value frozen at the
// update or writes one nothing reads. `Documentations/Internal/SettingsStorage.md`
// says what stays here and why.
extension UserDefaults.DefaultsKeys {
    // Data tables. Not preferences anyone edits on a pane, and written on
    // background queues and read straight back, which `UserDefaults` allows
    // from any thread.
    static let noSearchingTrackIds = Key<[String]>("NoSearchingTrackIds")
    static let noSearchingAlbumNames = Key<[String]>("NoSearchingAlbumNames")
    /// Track id -> the lyrics file the user picked by hand, encoded by
    /// `LyricsSelectionOverrideTable`. Consulted before every automatic lookup
    /// so a manual pick is not undone by an embedded or beside-track file.
    static let lyricsSelectionOverrides = Key<[String: String]>("LyricsSelectionOverrides")
    /// Track id -> a fingerprint of the lyrics LyricsX last wrote into Music
    /// for that track, encoded by `MusicLyricsWriteRecord`. Automatic writing
    /// only replaces what this says LyricsX wrote, so the user's own lyrics in
    /// Music are left alone.
    static let lyricsWrittenToMusic = Key<[String: String]>("LyricsWrittenToMusic")
    /// `PlaybackRouteLyricsOffsets.storedData`: the offsets set per player and
    /// output device, added on top of the global offset.
    static let playbackRouteLyricsOffsets = Key<Data?>("PlaybackRouteLyricsOffsets")
    /// `TrackLyricsOffsets.storedData`: offsets keyed by track and matched to the source lyrics.
    static let trackLyricsOffsets = Key<Data?>("TrackLyricsOffsets")

    // Running state: what the app remembers about itself between launches,
    // not a choice made in the settings.
    /// The Translation settings page's line about the last translation,
    /// written from wherever a translation ends. The stored name dates from
    /// when AI translation was the only engine.
    static let lyricsTranslationStatus = Key<String>("AILyricsTranslationStatus")
    static let isShowLyricsHUD = Key<Bool>("isShowLyricsHUD")
    static let appleMusicLyricsWindowPinned = Key<Bool>("AppleMusicLyricsWindowPinned")
    /// Where the desktop lyrics were dragged to, as fractions of the screen.
    static let desktopLyricsXPositionFactor = Key<CGFloat>("DesktopLyricsXPositionFactor")
    static let desktopLyricsYPositionFactor = Key<CGFloat>("DesktopLyricsYPositionFactor")
    static let isInMASReview = Key<Bool?>("isInMASReview")

    // LyricsXHelper's channel, written only into `sharedDefaults`, which the
    // helper reads under these names. The two preferences live in `Settings`;
    // `AppDelegate` mirrors them here, so these declarations stand for the
    // suite's copy and are not to be used with `UserDefaults.standard`.
    static let helperLaunchAndQuitWithPlayer = Key<Bool>("LaunchAndQuitWithPlayer")
    static let helperPreferredPlayerIndex = Key<Int>("PreferredPlayerIndex")
    static let launchHelperTime = Key<Date?>("launchHelperTime")

    // Old keys, kept for a downgraded build to find. Nothing moves them into
    // `Settings` again or deletes them.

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
    /// The on/off switch for AI translation that the engine choice replaced.
    /// Nothing in the app reads or writes it any more: the settings migration
    /// reads it once, by name, to pick the engine of someone who never chose
    /// one, and it stays as it was at the update for a downgraded build.
    static let aiLyricsTranslationEnabled = Key<Bool>("AILyricsTranslationEnabled")
    /// Superseded by the ordering mode in `Settings`, which `UserDefaultsMigrator`
    /// seeds from it once. Unlike the other old keys it is still written,
    /// kept in step with the mode by the Lyrics Sources settings page
    /// (`LyricsSourceOrderingMode.legacySourcePriorityEnabled`), so a
    /// downgraded build lands on the nearest equivalent.
    static let lyricsSourcePriorityEnabled = Key<Bool>("LyricsSourcePriorityEnabled")
    /// Where the Musixmatch token sat in plain text before it moved to the
    /// Keychain. Only `LyricsSourceTokenStore` reads it, to move a token still here.
    static let musixmatchToken = Key<String?>("MusixmatchToken")
    /// Where the Apple Music token sat in plain text before it moved to the
    /// Keychain. Only `LyricsSourceTokenStore` reads it, to move a token still here.
    static let appleMusicMediaUserToken = Key<String?>("AppleMusicMediaUserToken")

    // The system's keys: the General settings page's language choice sets
    // the app's `AppleLanguages`, which AppKit reads at launch, and remembers
    // the choice beside it.
    static let appleLanguages = Key<[String]>("AppleLanguages")
    static let selectedLanguage = Key<String?>("SelectedLanguage")

    // Hidden switches. `defaults write` is their only interface, or the one
    // their documentation promises, and it takes effect at once.
    /// The most frames a second a long menu bar lyric, or its karaoke
    /// progress, moves at on macOS 26 and later, for comparing scroll
    /// smoothness against CPU by eye.
    /// Zero or absent means `MenuBarMarqueeLabel`'s default, 60; anything
    /// above the display's refresh rate simply follows the display. Read at
    /// runtime, so `defaults write` takes effect on the next frame.
    static let menuBarLyricsScrollFramesPerSecond = Key<Int>("MenuBarLyricsScrollFramesPerSecond")
    /// A `LyricsSearchPanelLayout` raw value, read and written through that
    /// type; picked on the Lab settings page, which writes it here rather
    /// than into `Settings` because the panel follows a `defaults write` at
    /// once. A switch for comparing the two layouts, removed with the layout
    /// that loses.
    static let lyricsSearchPanelLayout = Key<String?>(LyricsSearchPanelLayout.userDefaultsKey)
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
