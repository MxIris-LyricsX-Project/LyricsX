import CoreGraphics
import Foundation
import GenericID
import LyricsFoundation

// Only what stays in `UserDefaults`. The preferences the settings window and
// the status menu change live in `Settings` (LyricsSettings),
// stored in `Settings.json`; read them through `@Dependency(\.settings)` on
// the main thread and `@Dependency(\.settingsSnapshot)` anywhere else. Their
// old keys are not declared here, so nothing reads a value frozen at the
// update or writes one nothing reads. `Documentations/Internal/SettingsStorage.md`
// says what stays here and why.
public extension UserDefaults.DefaultsKeys {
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
    /// The offsets the user set on tracks' local lyrics, each kept until the
    /// lyrics' source holds it. Keyed by track and source together; read and
    /// written through `TrackLyricsOffsets` only.
    static let trackLyricsOffsets = Key<[String: String]>("TrackLyricsOffsets")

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
    /// Where the current track is, for the next launch to go on from; read and
    /// written through `PlaybackPositionRecordStore` only.
    static let playbackPositionRecord = Key<Data?>("PlaybackPositionRecord")

    // LyricsXHelper's channel, written only into `sharedDefaults`, which the
    // helper reads under these names. The two preferences live in `Settings`;
    // `AppDelegate` mirrors them here, so these declarations stand for the
    // suite's copy and are not to be used with `UserDefaults.standard`.
    static let helperLaunchAndQuitWithPlayer = Key<Bool>("LaunchAndQuitWithPlayer")
    static let helperPreferredPlayerIndex = Key<Int>("PreferredPlayerIndex")
    static let launchHelperTime = Key<Date?>("launchHelperTime")

    // Old keys, kept for a downgraded build to find. Nothing moves them into
    // `Settings` again or deletes them.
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
    static let aiLyricsTranslationEnabled = Key<Bool>("AILyricsTranslationEnabled")
    static let lyricsSourcePriorityEnabled = Key<Bool>("LyricsSourcePriorityEnabled")
    static let musixmatchToken = Key<String?>("MusixmatchToken")
    static let appleMusicMediaUserToken = Key<String?>("AppleMusicMediaUserToken")

    // The system's keys: the General settings page's language choice sets
    // the app's `AppleLanguages`, which AppKit reads at launch, and remembers
    // the choice beside it.
    static let appleLanguages = Key<[String]>("AppleLanguages")
    static let selectedLanguage = Key<String?>("SelectedLanguage")

    // Hidden switches. `defaults write` is their only interface, or the one
    // their documentation promises, and it takes effect at once.
    static let menuBarLyricsScrollFramesPerSecond = Key<Int>("MenuBarLyricsScrollFramesPerSecond")
    static let lyricsSearchPanelLayout = Key<String?>(LyricsSearchPanelLayout.userDefaultsKey)
}

extension CGFloat: @retroactive DefaultConstructible {}
