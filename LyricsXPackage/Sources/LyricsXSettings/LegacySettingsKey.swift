import Foundation

/// One preference that moved from `UserDefaults` into ``Settings``: the key it
/// was stored under there, and how a value stored under it becomes the field's.
///
/// ``all`` lists every moved key once. The migration copies through it, and
/// the Cocoa Bindings proxy the old settings window binds to,
/// ``SettingsBindingValues``, reads and writes through it under the same
/// names.
struct LegacySettingsKey: Sendable {
    /// The `UserDefaults` key, such as `DesktopLyricsColor`.
    let name: String

    /// Copies `storedValue`, as `UserDefaults` held it, into the field.
    /// Returns `false` and leaves the field alone when the value is not of a
    /// type the field can take.
    let migrate: @Sendable (_ storedValue: Any, _ snapshot: inout SettingsSnapshot) -> Bool

    /// The field's value as `UserDefaults` would hold it: an `NSNumber` for a
    /// number or a switch, the archive for a colour, `nil` for an empty
    /// optional.
    let legacyValue: @Sendable (_ snapshot: SettingsSnapshot) -> Any?

    /// Puts a value a Cocoa binding hands over into the field: what
    /// ``migrate`` takes, or `nil` (also `NSNull`) — the null placeholder —
    /// which empties an optional field and is refused by any other.
    let assignBindingValue: @Sendable (_ bindingValue: Any?, _ snapshot: inout SettingsSnapshot) -> BindingValueAssignment

    /// Whether the field holds a colour, which `UserDefaults` held — and a
    /// binding reads and writes — as a keyed archive.
    let holdsArchivedColor: Bool

    /// Whether the field holds different values in the two snapshots.
    let valueDiffers: @Sendable (_ firstSnapshot: SettingsSnapshot, _ secondSnapshot: SettingsSnapshot) -> Bool

    private init<Value: Equatable & Sendable>(
        _ name: String,
        _ keyPath: WritableKeyPath<SettingsSnapshot, Value> & Sendable,
        _ conversion: LegacyValueConversion<Value>
    ) {
        self.name = name
        holdsArchivedColor = conversion.holdsArchivedColor
        migrate = { storedValue, snapshot in
            guard let value = conversion.decode(storedValue) else { return false }
            snapshot[keyPath: keyPath] = value
            return true
        }
        legacyValue = { snapshot in
            conversion.encode(snapshot[keyPath: keyPath])
        }
        assignBindingValue = { bindingValue, snapshot in
            let value: Value
            if let bindingValue, !(bindingValue is NSNull) {
                guard let decodedValue = conversion.decode(bindingValue) else { return .refusedForItsType }
                value = decodedValue
            } else {
                guard let emptyValue = conversion.emptyValue else { return .refusedAsEmpty }
                value = emptyValue
            }
            snapshot[keyPath: keyPath] = value
            return .assigned
        }
        valueDiffers = { firstSnapshot, secondSnapshot in
            firstSnapshot[keyPath: keyPath] != secondSnapshot[keyPath: keyPath]
        }
    }

    /// Every key that moved, once each, by settings page. The names are the
    /// ones `LyricsX/Utility/Global.swift` declared: the field name with its
    /// first letter capitalised, except the four translation fields stored
    /// under an `AILyricsTranslation…` key.
    static let all: [LegacySettingsKey] = [
        // General
        LegacySettingsKey("PreferredPlayerIndex", \.general.preferredPlayerIndex, .integer),
        LegacySettingsKey("LaunchAndQuitWithPlayer", \.general.launchAndQuitWithPlayer, .bool),
        LegacySettingsKey("LyricsSavingPathPopUpIndex", \.general.lyricsSavingPathPopUpIndex, .integer),
        LegacySettingsKey("LyricsCustomSavingPathBookmark", \.general.lyricsCustomSavingPathBookmark, .optionalData),
        LegacySettingsKey("LoadLyricsBesideTrack", \.general.loadLyricsBesideTrack, .bool),
        LegacySettingsKey("WriteBackToLyricsBesideTrack", \.general.writeBackToLyricsBesideTrack, .bool),
        LegacySettingsKey("IgnoreCachedLyricsLibrary", \.general.ignoreCachedLyricsLibrary, .bool),
        LegacySettingsKey("StrictSearchEnabled", \.general.strictSearchEnabled, .bool),
        LegacySettingsKey("StripSearchTitleBracketsEnabled", \.general.stripSearchTitleBracketsEnabled, .bool),
        LegacySettingsKey("PreferBilingualLyrics", \.general.preferBilingualLyrics, .bool),
        LegacySettingsKey("ChineseConversionIndex", \.general.chineseConversionIndex, .integer),
        LegacySettingsKey("HideMenuBarItems", \.general.hideMenuBarItems, .bool),
        LegacySettingsKey("ReceiveBetaUpdates", \.general.receiveBetaUpdates, .bool),
        LegacySettingsKey("GlobalLyricsOffset", \.general.globalLyricsOffset, .integer),
        // DesktopLyrics
        LegacySettingsKey("DesktopLyricsEnabled", \.desktopLyrics.desktopLyricsEnabled, .bool),
        LegacySettingsKey("DesktopLyricsOneLineMode", \.desktopLyrics.desktopLyricsOneLineMode, .bool),
        LegacySettingsKey("DesktopLyricsVerticalMode", \.desktopLyrics.desktopLyricsVerticalMode, .bool),
        LegacySettingsKey("DesktopLyricsDraggable", \.desktopLyrics.desktopLyricsDraggable, .bool),
        LegacySettingsKey("DesktopLyricsEnableFurigana", \.desktopLyrics.desktopLyricsEnableFurigana, .bool),
        LegacySettingsKey("DesktopLyricsUseSourceKana", \.desktopLyrics.desktopLyricsUseSourceKana, .bool),
        LegacySettingsKey("DesktopLyricsEnableRomajin", \.desktopLyrics.desktopLyricsEnableRomajin, .bool),
        LegacySettingsKey("DesktopLyricsFontName", \.desktopLyrics.desktopLyricsFontName, .string),
        LegacySettingsKey("DesktopLyricsFontSize", \.desktopLyrics.desktopLyricsFontSize, .integer),
        LegacySettingsKey("DesktopLyricsFontNameFallback", \.desktopLyrics.desktopLyricsFontNameFallback, .strings),
        LegacySettingsKey("DesktopLyricsColor", \.desktopLyrics.desktopLyricsColor, .colour),
        LegacySettingsKey("DesktopLyricsProgressColor", \.desktopLyrics.desktopLyricsProgressColor, .colour),
        LegacySettingsKey("DesktopLyricsShadowColor", \.desktopLyrics.desktopLyricsShadowColor, .colour),
        LegacySettingsKey("DesktopLyricsBackgroundColor", \.desktopLyrics.desktopLyricsBackgroundColor, .colour),
        LegacySettingsKey("HideLyricsWhenMousePassingBy", \.desktopLyrics.hideLyricsWhenMousePassingBy, .bool),
        LegacySettingsKey("DisableLyricsWhenPaused", \.desktopLyrics.disableLyricsWhenPaused, .bool),
        LegacySettingsKey("DisableLyricsWhenSreenShot", \.desktopLyrics.disableLyricsWhenSreenShot, .bool),
        // LyricsWindow
        LegacySettingsKey("LyricsWindowFontName", \.lyricsWindow.lyricsWindowFontName, .string),
        LegacySettingsKey("LyricsWindowFontSize", \.lyricsWindow.lyricsWindowFontSize, .integer),
        LegacySettingsKey("LyricsWindowTextColor", \.lyricsWindow.lyricsWindowTextColor, .colour),
        LegacySettingsKey("LyricsWindowHighlightColor", \.lyricsWindow.lyricsWindowHighlightColor, .colour),
        LegacySettingsKey("UseAppleMusicLyricsWindow", \.lyricsWindow.useAppleMusicLyricsWindow, .bool),
        // MenuBar
        LegacySettingsKey("MenuBarLyricsEnabled", \.menuBar.menuBarLyricsEnabled, .bool),
        LegacySettingsKey("CombinedMenubarLyrics", \.menuBar.combinedMenubarLyrics, .bool),
        LegacySettingsKey("MenuBarPlaybackControlsEnabled", \.menuBar.menuBarPlaybackControlsEnabled, .bool),
        LegacySettingsKey("MenuBarHidesLyricsWhenPaused", \.menuBar.menuBarHidesLyricsWhenPaused, .bool),
        LegacySettingsKey("MenuBarKaraokeProgressEnabled", \.menuBar.menuBarKaraokeProgressEnabled, .bool),
        LegacySettingsKey("MenuBarKaraokeProgressColor", \.menuBar.menuBarKaraokeProgressColor, .optionalColour),
        LegacySettingsKey("TouchBarLyricsEnabled", \.menuBar.touchBarLyricsEnabled, .bool),
        // Filter
        LegacySettingsKey("LyricsFilterEnabled", \.filter.lyricsFilterEnabled, .bool),
        LegacySettingsKey("LyricsFilterKeys", \.filter.lyricsFilterKeys, .strings),
        // LyricsSources
        LegacySettingsKey("LyricsSourceOrderingMode", \.lyricsSources.lyricsSourceOrderingMode, .integer),
        LegacySettingsKey("LyricsSourcePriorityOrder", \.lyricsSources.lyricsSourcePriorityOrder, .strings),
        LegacySettingsKey("DisabledLyricsSources", \.lyricsSources.disabledLyricsSources, .strings),
        LegacySettingsKey("LyricsPriorityWindow", \.lyricsSources.lyricsPriorityWindow, .double),
        LegacySettingsKey("ArtworkSimilarityBoostEnabled", \.lyricsSources.artworkSimilarityBoostEnabled, .bool),
        LegacySettingsKey("PlayerLyricsSourceBoostEnabled", \.lyricsSources.playerLyricsSourceBoostEnabled, .bool),
        LegacySettingsKey("HighResolutionPanelArtworkEnabled", \.lyricsSources.highResolutionPanelArtworkEnabled, .bool),
        LegacySettingsKey("AppleMusicNameRecoveryEnabled", \.lyricsSources.appleMusicNameRecoveryEnabled, .bool),
        LegacySettingsKey("AppleMusicStorefront", \.lyricsSources.appleMusicStorefront, .optionalString),
        LegacySettingsKey("AppleMusicLanguage", \.lyricsSources.appleMusicLanguage, .optionalString),
        // Translation
        LegacySettingsKey("LyricsTranslationEngine", \.translation.lyricsTranslationEngine, .optionalString),
        LegacySettingsKey("PreferredLyricsTranslationLanguage", \.translation.preferredLyricsTranslationLanguage, .optionalString),
        LegacySettingsKey("AILyricsTranslationTargetLanguage", \.translation.lyricsTranslationTargetLanguage, .string),
        LegacySettingsKey("AILyricsTranslationEndpoint", \.translation.aiLyricsTranslationEndpoint, .string),
        LegacySettingsKey("AILyricsTranslationModel", \.translation.aiLyricsTranslationModel, .string),
        LegacySettingsKey("AILyricsTranslationPrompt", \.translation.aiLyricsTranslationPrompt, .string),
        // Lab
        LegacySettingsKey("UseSystemWideNowPlaying", \.lab.useSystemWideNowPlaying, .bool),
        LegacySettingsKey("SystemWideNowPlayingAppList", \.lab.systemWideNowPlayingAppList, .strings),
        LegacySettingsKey("WriteToiTunesAutomatically", \.lab.writeToiTunesAutomatically, .bool),
        LegacySettingsKey("WriteiTunesWithTranslation", \.lab.writeiTunesWithTranslation, .bool),
        LegacySettingsKey("WriteiTunesConvertToPlainLRC", \.lab.writeiTunesConvertToPlainLRC, .bool),
    ]

    /// ``all`` by ``name``.
    static let named: [String: LegacySettingsKey] = Dictionary(uniqueKeysWithValues: all.map { ($0.name, $0) })
}

/// What became of a value a Cocoa binding handed to ``LegacySettingsKey/assignBindingValue``.
enum BindingValueAssignment: Sendable, Equatable {
    case assigned
    /// `nil` for a field that cannot be empty; ``SettingsBindingValues`` puts
    /// the field's default back, as `NSUserDefaultsController` did by removing the key.
    case refusedAsEmpty
    /// A value of a type the field cannot take; the field is left alone.
    case refusedForItsType
}

/// How a value `UserDefaults` held becomes a field's value, and back.
///
/// `decode` takes what `persistentDomain(forName:)` returns — property-list
/// objects — and answers `nil` for a value of the wrong type.
struct LegacyValueConversion<Value: Sendable>: Sendable {
    let decode: @Sendable (Any) -> Value?
    let encode: @Sendable (Value) -> Any?
    /// The value `nil` stands for, for a field that can be empty; `nil` for
    /// one that cannot.
    let emptyValue: Value?
    /// Whether the value is a colour, kept as a keyed archive.
    let holdsArchivedColor: Bool

    init(
        decode: @escaping @Sendable (Any) -> Value?,
        encode: @escaping @Sendable (Value) -> Any?,
        emptyValue: Value? = nil,
        holdsArchivedColor: Bool = false
    ) {
        self.decode = decode
        self.encode = encode
        self.emptyValue = emptyValue
        self.holdsArchivedColor = holdsArchivedColor
    }
}

extension LegacyValueConversion where Value == Bool {
    /// Any number, as `UserDefaults.bool(forKey:)` read one. A property list
    /// stores a switch as a boolean, which arrives as an `NSNumber` too.
    static var bool: Self {
        Self(
            decode: { ($0 as? NSNumber)?.boolValue },
            encode: { NSNumber(value: $0) }
        )
    }
}

extension LegacyValueConversion where Value == Int {
    /// A number, or a string that parses as an integer:
    /// `UserDefaults.plist` once registered `LyricsWindowFontSize` as `"13"`,
    /// which `UserDefaults.integer(forKey:)` read as 13.
    static var integer: Self {
        Self(
            decode: { storedValue in
                if let number = storedValue as? NSNumber {
                    return number.intValue
                }
                if let string = storedValue as? String {
                    return Int(string.trimmingCharacters(in: .whitespaces))
                }
                return nil
            },
            encode: { NSNumber(value: $0) }
        )
    }
}

extension LegacyValueConversion where Value == Double {
    static var double: Self {
        Self(
            decode: { ($0 as? NSNumber)?.doubleValue },
            encode: { NSNumber(value: $0) }
        )
    }
}

extension LegacyValueConversion where Value == String {
    static var string: Self {
        Self(
            decode: { $0 as? String },
            encode: { $0 }
        )
    }
}

extension LegacyValueConversion where Value == String? {
    static var optionalString: Self {
        Self(
            decode: { storedValue in (storedValue as? String).map { .some($0) } },
            encode: { $0 },
            emptyValue: .some(nil)
        )
    }
}

extension LegacyValueConversion where Value == [String] {
    static var strings: Self {
        Self(
            decode: { $0 as? [String] },
            encode: { $0 }
        )
    }
}

extension LegacyValueConversion where Value == Data? {
    static var optionalData: Self {
        Self(
            decode: { storedValue in (storedValue as? Data).map { .some($0) } },
            encode: { $0 },
            emptyValue: .some(nil)
        )
    }
}

extension LegacyValueConversion where Value == ArchivedColor {
    /// The archive's bytes, unchanged, as long as they hold a colour: an
    /// archive that does not would otherwise be kept for good.
    static var colour: Self {
        Self(
            decode: { storedValue in
                guard let data = storedValue as? Data else { return nil }
                let archivedColor = ArchivedColor(archivedData: data)
                return archivedColor.color == nil ? nil : archivedColor
            },
            encode: { $0.archivedData },
            holdsArchivedColor: true
        )
    }
}

extension LegacyValueConversion where Value == ArchivedColor? {
    static var optionalColour: Self {
        Self(
            decode: { storedValue in LegacyValueConversion<ArchivedColor>.colour.decode(storedValue).map { .some($0) } },
            encode: { $0?.archivedData },
            emptyValue: .some(nil),
            holdsArchivedColor: true
        )
    }
}
