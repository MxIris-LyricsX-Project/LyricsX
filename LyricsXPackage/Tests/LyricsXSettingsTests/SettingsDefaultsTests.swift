import AppKit
import Foundation
import Testing
@testable import LyricsXSettings

// Every default in the model has to be what the app read from `UserDefaults`
// before the move, or a user who never touched a preference sees it change.
// What the app read was: the value `UserDefaults.plist` registered, the value
// `AppDelegate.registerUserDefaults()` registered in code, a read site's own
// fallback, or — for a key nobody registered — what GenericID returned for it
// (false, 0, "", [] or nil).

/// What `LyricsX/Supporting Files/UserDefaults.plist` registered before the
/// move, copied from it as the feature branch left `develop`. Frozen: the
/// plist no longer registers the moved keys, and these are the values the
/// model's defaults have to match.
private let registeredDefaultsURL = Bundle.module.url(
    forResource: "RegisteredDefaultsBeforeSettingsMigration",
    withExtension: "plist",
    subdirectory: "Fixtures"
)

/// Keys the plist registered that stay in `UserDefaults`, or that nothing
/// read, and so have no field.
private let registeredKeysWithoutAField: Set<String> = [
    "DesktopLyricsInsetBottom",
    "DesktopLyricsInsetBottomEnabled",
    "LyricsSourcePriorityEnabled",
    "NSApplicationCrashOnExceptions",
]

/// The values `AppDelegate.registerUserDefaults()` registered in code before
/// the move, copied from it: GenericID archives a colour with
/// `NSKeyedArchiver.archivedData(withRootObject:)`.
private func registerCodeDefaults(in defaults: UserDefaults, preferredLanguage: String) {
    func archived(_ color: NSColor) -> Data {
        try! NSKeyedArchiver.archivedData(withRootObject: color, requiringSecureCoding: false)
    }
    let languageDefaults = registeredLanguageDefaults(preferredLanguage: preferredLanguage)
    defaults.register(defaults: [
        "DesktopLyricsColor": archived(#colorLiteral(red: 1, green: 1, blue: 1, alpha: 1)),
        "DesktopLyricsProgressColor": archived(#colorLiteral(red: 0.1985405816, green: 1, blue: 0.8664234302, alpha: 1)),
        "DesktopLyricsShadowColor": archived(#colorLiteral(red: 0, green: 1, blue: 0.8333333333, alpha: 1)),
        "DesktopLyricsBackgroundColor": archived(#colorLiteral(red: 0, green: 0, blue: 0, alpha: 0.6041579279)),
        "LyricsWindowTextColor": archived(#colorLiteral(red: 0.7540688515, green: 0.7540867925, blue: 0.7540771365, alpha: 1)),
        "LyricsWindowHighlightColor": archived(#colorLiteral(red: 0.8866666667, green: 1, blue: 0.8, alpha: 1)),
        "PreferBilingualLyrics": languageDefaults.preferBilingualLyrics,
        "ChineseConversionIndex": languageDefaults.chineseConversionIndex,
    ])
}

/// The rule `registerUserDefaults()` registered the two language-dependent
/// values by before the move, copied from it (`isZh`, `isHant` there).
private func registeredLanguageDefaults(preferredLanguage: String) -> (preferBilingualLyrics: Bool, chineseConversionIndex: Int) {
    let isChinese = preferredLanguage.hasPrefix("zh") || preferredLanguage.hasPrefix("yue")
    let isTraditionalChinese = isChinese && (preferredLanguage.contains("-Hant") || preferredLanguage.contains("-HK"))
    return (isChinese, isTraditionalChinese ? 2 : 0)
}

/// One field: what `UserDefaults` gave the app for its key, and what the model's default is.
private struct FieldDefault {
    let legacyKey: String
    let valueBefore: (UserDefaults) -> String
    let modelDefault: (SettingsSnapshot) -> String
}

private func field<Value>(
    _ legacyKey: String,
    _ keyPath: KeyPath<SettingsSnapshot, Value>,
    before readBefore: @escaping (UserDefaults, String) -> Value
) -> FieldDefault {
    FieldDefault(
        legacyKey: legacyKey,
        valueBefore: { String(describing: readBefore($0, legacyKey)) },
        modelDefault: { String(describing: $0[keyPath: keyPath]) }
    )
}

// How GenericID read each kind of key, unset keys included.
private func bool(_ key: String, _ keyPath: KeyPath<SettingsSnapshot, Bool>) -> FieldDefault {
    field(key, keyPath) { $0.bool(forKey: $1) }
}

private func integer(_ key: String, _ keyPath: KeyPath<SettingsSnapshot, Int>) -> FieldDefault {
    // `integer(forKey:)` also reads the string "13" the plist registers for
    // `LyricsWindowFontSize` as 13.
    field(key, keyPath) { $0.integer(forKey: $1) }
}

private func string(_ key: String, _ keyPath: KeyPath<SettingsSnapshot, String>) -> FieldDefault {
    field(key, keyPath) { $0.string(forKey: $1) ?? "" }
}

private func optionalString(_ key: String, _ keyPath: KeyPath<SettingsSnapshot, String?>) -> FieldDefault {
    field(key, keyPath) { $0.string(forKey: $1) }
}

private func strings(_ key: String, _ keyPath: KeyPath<SettingsSnapshot, [String]>) -> FieldDefault {
    field(key, keyPath) { $0.stringArray(forKey: $1) ?? [] }
}

private func optionalData(_ key: String, _ keyPath: KeyPath<SettingsSnapshot, Data?>) -> FieldDefault {
    field(key, keyPath) { $0.data(forKey: $1) }
}

/// Compared byte for byte: the migration copies these archives unchanged.
private func colour(_ key: String, _ keyPath: KeyPath<SettingsSnapshot, ArchivedColor>) -> FieldDefault {
    FieldDefault(
        legacyKey: key,
        valueBefore: { String(describing: $0.data(forKey: key)?.base64EncodedString()) },
        modelDefault: { String(describing: Optional($0[keyPath: keyPath].archivedData.base64EncodedString())) }
    )
}

private func optionalColour(_ key: String, _ keyPath: KeyPath<SettingsSnapshot, ArchivedColor?>) -> FieldDefault {
    FieldDefault(
        legacyKey: key,
        valueBefore: { String(describing: $0.data(forKey: key)?.base64EncodedString()) },
        modelDefault: { String(describing: $0[keyPath: keyPath]?.archivedData.base64EncodedString()) }
    )
}

private var fieldDefaults: [FieldDefault] {
    [
    // General
    integer("PreferredPlayerIndex", \.general.preferredPlayerIndex),
    bool("LaunchAndQuitWithPlayer", \.general.launchAndQuitWithPlayer),
    integer("LyricsSavingPathPopUpIndex", \.general.lyricsSavingPathPopUpIndex),
    optionalData("LyricsCustomSavingPathBookmark", \.general.lyricsCustomSavingPathBookmark),
    bool("LoadLyricsBesideTrack", \.general.loadLyricsBesideTrack),
    bool("WriteBackToLyricsBesideTrack", \.general.writeBackToLyricsBesideTrack),
    bool("IgnoreCachedLyricsLibrary", \.general.ignoreCachedLyricsLibrary),
    bool("StrictSearchEnabled", \.general.strictSearchEnabled),
    bool("StripSearchTitleBracketsEnabled", \.general.stripSearchTitleBracketsEnabled),
    bool("PreferBilingualLyrics", \.general.preferBilingualLyrics),
    integer("ChineseConversionIndex", \.general.chineseConversionIndex),
    bool("HideMenuBarItems", \.general.hideMenuBarItems),
    bool("ReceiveBetaUpdates", \.general.receiveBetaUpdates),
    integer("GlobalLyricsOffset", \.general.globalLyricsOffset),
    // DesktopLyrics
    bool("DesktopLyricsEnabled", \.desktopLyrics.desktopLyricsEnabled),
    bool("DesktopLyricsOneLineMode", \.desktopLyrics.desktopLyricsOneLineMode),
    bool("DesktopLyricsVerticalMode", \.desktopLyrics.desktopLyricsVerticalMode),
    bool("DesktopLyricsDraggable", \.desktopLyrics.desktopLyricsDraggable),
    bool("DesktopLyricsEnableFurigana", \.desktopLyrics.desktopLyricsEnableFurigana),
    bool("DesktopLyricsUseSourceKana", \.desktopLyrics.desktopLyricsUseSourceKana),
    bool("DesktopLyricsEnableRomajin", \.desktopLyrics.desktopLyricsEnableRomajin),
    string("DesktopLyricsFontName", \.desktopLyrics.desktopLyricsFontName),
    integer("DesktopLyricsFontSize", \.desktopLyrics.desktopLyricsFontSize),
    strings("DesktopLyricsFontNameFallback", \.desktopLyrics.desktopLyricsFontNameFallback),
    colour("DesktopLyricsColor", \.desktopLyrics.desktopLyricsColor),
    colour("DesktopLyricsProgressColor", \.desktopLyrics.desktopLyricsProgressColor),
    colour("DesktopLyricsShadowColor", \.desktopLyrics.desktopLyricsShadowColor),
    colour("DesktopLyricsBackgroundColor", \.desktopLyrics.desktopLyricsBackgroundColor),
    bool("HideLyricsWhenMousePassingBy", \.desktopLyrics.hideLyricsWhenMousePassingBy),
    bool("DisableLyricsWhenPaused", \.desktopLyrics.disableLyricsWhenPaused),
    bool("DisableLyricsWhenSreenShot", \.desktopLyrics.disableLyricsWhenSreenShot),
    // LyricsWindow
    string("LyricsWindowFontName", \.lyricsWindow.lyricsWindowFontName),
    integer("LyricsWindowFontSize", \.lyricsWindow.lyricsWindowFontSize),
    colour("LyricsWindowTextColor", \.lyricsWindow.lyricsWindowTextColor),
    colour("LyricsWindowHighlightColor", \.lyricsWindow.lyricsWindowHighlightColor),
    bool("UseAppleMusicLyricsWindow", \.lyricsWindow.useAppleMusicLyricsWindow),
    // MenuBar
    bool("MenuBarLyricsEnabled", \.menuBar.menuBarLyricsEnabled),
    bool("CombinedMenubarLyrics", \.menuBar.combinedMenubarLyrics),
    bool("MenuBarPlaybackControlsEnabled", \.menuBar.menuBarPlaybackControlsEnabled),
    bool("MenuBarHidesLyricsWhenPaused", \.menuBar.menuBarHidesLyricsWhenPaused),
    bool("MenuBarKaraokeProgressEnabled", \.menuBar.menuBarKaraokeProgressEnabled),
    // Unset means the system accent colour (PreferenceLabViewController, MenuBarLyricsController).
    optionalColour("MenuBarKaraokeProgressColor", \.menuBar.menuBarKaraokeProgressColor),
    bool("TouchBarLyricsEnabled", \.menuBar.touchBarLyricsEnabled),
    // Filter
    bool("LyricsFilterEnabled", \.filter.lyricsFilterEnabled),
    strings("LyricsFilterKeys", \.filter.lyricsFilterKeys),
    // LyricsSources
    integer("LyricsSourceOrderingMode", \.lyricsSources.lyricsSourceOrderingMode),
    strings("LyricsSourcePriorityOrder", \.lyricsSources.lyricsSourcePriorityOrder),
    strings("DisabledLyricsSources", \.lyricsSources.disabledLyricsSources),
    // Never registered; its one read site, in AppController, falls back to 5 seconds.
    field("LyricsPriorityWindow", \.lyricsSources.lyricsPriorityWindow) { ($0.object(forKey: $1) as? Double) ?? 5 },
    bool("ArtworkSimilarityBoostEnabled", \.lyricsSources.artworkSimilarityBoostEnabled),
    bool("PlayerLyricsSourceBoostEnabled", \.lyricsSources.playerLyricsSourceBoostEnabled),
    bool("HighResolutionPanelArtworkEnabled", \.lyricsSources.highResolutionPanelArtworkEnabled),
    bool("AppleMusicNameRecoveryEnabled", \.lyricsSources.appleMusicNameRecoveryEnabled),
    optionalString("AppleMusicStorefront", \.lyricsSources.appleMusicStorefront),
    optionalString("AppleMusicLanguage", \.lyricsSources.appleMusicLanguage),
    // Translation
    optionalString("LyricsTranslationEngine", \.translation.lyricsTranslationEngine),
    optionalString("PreferredLyricsTranslationLanguage", \.translation.preferredLyricsTranslationLanguage),
    string("AILyricsTranslationTargetLanguage", \.translation.lyricsTranslationTargetLanguage),
    string("AILyricsTranslationEndpoint", \.translation.aiLyricsTranslationEndpoint),
    string("AILyricsTranslationModel", \.translation.aiLyricsTranslationModel),
    string("AILyricsTranslationPrompt", \.translation.aiLyricsTranslationPrompt),
    // Lab
    bool("UseSystemWideNowPlaying", \.lab.useSystemWideNowPlaying),
    strings("SystemWideNowPlayingAppList", \.lab.systemWideNowPlayingAppList),
    bool("WriteToiTunesAutomatically", \.lab.writeToiTunesAutomatically),
    bool("WriteiTunesWithTranslation", \.lab.writeiTunesWithTranslation),
    bool("WriteiTunesConvertToPlainLRC", \.lab.writeiTunesConvertToPlainLRC),
]
}

private func registeredPlistDefaults() throws -> [String: Any] {
    let data = try Data(contentsOf: try #require(registeredDefaultsURL))
    return try #require(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
}

/// Registration lives in memory only; nothing is written to a domain on disk.
/// The registration domain is shared by the whole process, so only one test
/// registers.
private func defaultsRegisteredAsTheAppDid(preferredLanguage: String) throws -> UserDefaults {
    let defaults = try #require(UserDefaults(suiteName: "LyricsXSettingsTests.\(UUID().uuidString)"))
    defaults.register(defaults: try registeredPlistDefaults())
    registerCodeDefaults(in: defaults, preferredLanguage: preferredLanguage)
    return defaults
}

@Test
func defaultsMatchWhatUserDefaultsReturnedBefore() throws {
    let defaults = try defaultsRegisteredAsTheAppDid(preferredLanguage: SettingsDefaultValues.systemPreferredLanguage)
    let modelDefaults = SettingsSnapshot(Settings())

    for fieldDefault in fieldDefaults {
        #expect(
            fieldDefault.modelDefault(modelDefaults) == fieldDefault.valueBefore(defaults),
            "\(fieldDefault.legacyKey)"
        )
    }
    #expect(modelDefaults == SettingsSnapshot())
}

/// The table above covers the 66 fields once each, and every key the plist
/// registered before the move is either one of them or stays in `UserDefaults` on purpose.
@Test
func everyRegisteredKeyHasAFieldDefault() throws {
    let legacyKeys = fieldDefaults.map(\.legacyKey)
    #expect(legacyKeys.count == 66)
    #expect(Set(legacyKeys).count == legacyKeys.count)

    let registeredKeys = Set(try registeredPlistDefaults().keys)
    #expect(registeredKeys.subtracting(legacyKeys).subtracting(registeredKeysWithoutAField).isEmpty)
}

@Test(arguments: ["en-US", "ja-JP", "zh-Hans-CN", "zh-Hant-TW", "zh-HK", "yue-Hant-HK", "yue-Hans-CN"])
func languageDependentDefaultsFollowTheOldRule(preferredLanguage: String) {
    let registered = registeredLanguageDefaults(preferredLanguage: preferredLanguage)

    #expect(SettingsDefaultValues.prefersBilingualLyrics(preferredLanguage: preferredLanguage) == registered.preferBilingualLyrics)
    #expect(SettingsDefaultValues.chineseConversionIndex(preferredLanguage: preferredLanguage) == registered.chineseConversionIndex)
}
