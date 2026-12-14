import Foundation
import OSToolbox

// The old AppKit settings window, the desktop lyrics view and a few controls
// bind to preferences by their `UserDefaults` names — `values.DesktopLyricsColor`
// on an `NSUserDefaultsController`. This file is what they bind to instead
// while that window lasts: the whole layer goes when the settings window moves
// to SwiftUI (proposal 0006).
//
// `SettingsBindingController`, the class a storyboard names, lives in this
// file on purpose. A storyboard finds it by name at run time, which the static
// linker cannot see; `SettingsAccess` refers to `SettingsBindingValues`, so
// keeping the two in one object file keeps the controller in the app.

/// The preferences under their old `UserDefaults` names, for Cocoa Bindings:
/// what `NSUserDefaultsController.values` was to the old settings window.
///
/// - Reading a key answers the field as `UserDefaults` held it: an `NSNumber`
///   for a number or a switch, the keyed archive for a colour (so the colour
///   transformer the bindings name keeps working), `nil` for an empty
///   optional.
/// - Writing a key puts the value into the live model, on the main thread.
///   `nil` — Cocoa Bindings' null placeholder — empties an optional field;
///   for any other field, and for a value of the wrong type, the write is
///   ignored and logged.
/// - When the model changes — through a binding, through code, or by a load
///   replacing it — every key whose value changed posts KVO, after the
///   snapshot reader and its publishers have the new value. Nothing is posted
///   for a key that kept its value.
///
/// The model has already changed by the time it is posted, so `willChange`
/// and `didChange` go out back to back: an observer asking for `.old` or
/// `.prior` sees the new value there too. Cocoa Bindings asks for neither.
@MainActor
@Loggable
public final class SettingsBindingValues: NSObject {
    /// The settings a write goes into. Weak: the access owns this object.
    weak var settingsAccess: SettingsAccess?

    /// Where reads come from, on whatever thread KVC asks.
    private nonisolated let snapshotReader: SettingsSnapshotReader

    init(snapshotReader: SettingsSnapshotReader) {
        self.snapshotReader = snapshotReader
        super.init()
    }

    /// The field stored under `key`, as `UserDefaults` held it. A key that
    /// never moved goes to `NSObject`, which raises for it, as KVC does.
    public nonisolated override func value(forKey key: String) -> Any? {
        guard let legacyKey = LegacySettingsKey.named[key] else {
            return super.value(forKey: key)
        }
        return legacyKey.legacyValue(snapshotReader.current)
    }

    /// Writes a value a binding hands over into the field stored under `key`.
    /// Main thread only, as every write to the settings is.
    public nonisolated override func setValue(_ value: Any?, forKey key: String) {
        guard let legacyKey = LegacySettingsKey.named[key] else {
            super.setValue(value, forKey: key)
            return
        }
        let valueTypeName = value.map { String(describing: type(of: $0)) } ?? "nil"
        // A binding hands over a property-list object or nil, which the table
        // only reads; carrying it onto the main actor shares nothing mutable.
        nonisolated(unsafe) let bindingValue = value
        MainActor.assumeIsolated {
            assign(bindingValue, valueTypeName: valueTypeName, to: legacyKey)
        }
    }

    public nonisolated override class func automaticallyNotifiesObservers(forKey key: String) -> Bool {
        // Every change is posted by `snapshotDidChange(from:to:)`, once.
        false
    }

    private func assign(_ bindingValue: Any?, valueTypeName: String, to legacyKey: LegacySettingsKey) {
        guard let settingsAccess else {
            #log(.error, "Ignored a binding's write to \(legacyKey.name, privacy: .public): the settings it belongs to are gone.")
            return
        }
        let snapshotBeforeWrite = SettingsSnapshot(settingsAccess.current)
        var snapshot = snapshotBeforeWrite
        switch legacyKey.assignBindingValue(bindingValue, &snapshot) {
        case .assigned:
            // Writes the branch only when the value changed, so writing back
            // what a control already shows does not save.
            settingsAccess.apply(snapshot)
        case .refusedAsEmpty:
            // NSUserDefaultsController removed the key for nil, which put the
            // registered default back: a cleared field goes back to the
            // field's default the same way.
            var resetSnapshot = snapshotBeforeWrite
            let defaultValue = legacyKey.legacyValue(SettingsSnapshot())
            if legacyKey.assignBindingValue(defaultValue, &resetSnapshot) == .assigned {
                settingsAccess.apply(resetSnapshot)
            }
        case .refusedForItsType:
            #log(.error, "Ignored a \(valueTypeName, privacy: .public) for \(legacyKey.name, privacy: .public), which cannot take one.")
        }
        // When the model did not change — a refused value, a cleared field
        // already at its default, a value the control already showed — no
        // change notification went out, and the control would keep showing
        // what it handed over. Tell it to read the field again, as
        // NSUserDefaultsController did after every write.
        if !legacyKey.valueDiffers(snapshotBeforeWrite, SettingsSnapshot(settingsAccess.current)) {
            willChangeValue(forKey: legacyKey.name)
            didChangeValue(forKey: legacyKey.name)
        }
    }

    /// Posts KVO for every key whose value differs between the two snapshots.
    /// The relay calls it after the snapshot reader and its publishers have
    /// `snapshot`.
    func snapshotDidChange(from previousSnapshot: SettingsSnapshot, to snapshot: SettingsSnapshot) {
        for legacyKey in LegacySettingsKey.all where legacyKey.valueDiffers(previousSnapshot, snapshot) {
            willChangeValue(forKey: legacyKey.name)
            didChangeValue(forKey: legacyKey.name)
        }
    }
}

/// The object a storyboard creates in place of an `NSUserDefaultsController`;
/// its bindings name `values.<Key>`, as they did there. Registered under this
/// plain name, so a storyboard names it with `customClass` alone.
@objc(SettingsBindingController)
public final class SettingsBindingController: NSObject {
    /// The live settings' ``SettingsBindingValues``.
    @objc public private(set) dynamic var values: SettingsBindingValues

    /// A storyboard creates the controller on the main thread, as it loads.
    override public init() {
        values = MainActor.assumeIsolated { SettingsAccess.shared.bindingValues }
        super.init()
    }
}

/// The preferences something binds to by name, under the name each had in
/// `UserDefaults` — the key a binding gives ``SettingsBindingValues``.
///
/// One case per key a storyboard binds as `values.<Key>` or the app's code
/// binds; a test reads both storyboards and the code to keep it so.
public enum SettingsBindingKey: String, CaseIterable, Sendable {
    // General
    case launchAndQuitWithPlayer = "LaunchAndQuitWithPlayer"
    case lyricsSavingPathPopUpIndex = "LyricsSavingPathPopUpIndex"
    case loadLyricsBesideTrack = "LoadLyricsBesideTrack"
    case writeBackToLyricsBesideTrack = "WriteBackToLyricsBesideTrack"
    case ignoreCachedLyricsLibrary = "IgnoreCachedLyricsLibrary"
    case strictSearchEnabled = "StrictSearchEnabled"
    case stripSearchTitleBracketsEnabled = "StripSearchTitleBracketsEnabled"
    case preferBilingualLyrics = "PreferBilingualLyrics"
    case chineseConversionIndex = "ChineseConversionIndex"
    case hideMenuBarItems = "HideMenuBarItems"
    case receiveBetaUpdates = "ReceiveBetaUpdates"
    case globalLyricsOffset = "GlobalLyricsOffset"
    // DesktopLyrics
    case desktopLyricsEnabled = "DesktopLyricsEnabled"
    case desktopLyricsOneLineMode = "DesktopLyricsOneLineMode"
    case desktopLyricsVerticalMode = "DesktopLyricsVerticalMode"
    case desktopLyricsDraggable = "DesktopLyricsDraggable"
    case desktopLyricsEnableFurigana = "DesktopLyricsEnableFurigana"
    case desktopLyricsUseSourceKana = "DesktopLyricsUseSourceKana"
    case desktopLyricsEnableRomajin = "DesktopLyricsEnableRomajin"
    case desktopLyricsColor = "DesktopLyricsColor"
    case desktopLyricsProgressColor = "DesktopLyricsProgressColor"
    case desktopLyricsShadowColor = "DesktopLyricsShadowColor"
    case desktopLyricsBackgroundColor = "DesktopLyricsBackgroundColor"
    case hideLyricsWhenMousePassingBy = "HideLyricsWhenMousePassingBy"
    case disableLyricsWhenPaused = "DisableLyricsWhenPaused"
    case disableLyricsWhenSreenShot = "DisableLyricsWhenSreenShot"
    // LyricsWindow
    case lyricsWindowFontName = "LyricsWindowFontName"
    case lyricsWindowFontSize = "LyricsWindowFontSize"
    case lyricsWindowTextColor = "LyricsWindowTextColor"
    case lyricsWindowHighlightColor = "LyricsWindowHighlightColor"
    case useAppleMusicLyricsWindow = "UseAppleMusicLyricsWindow"
    // MenuBar
    case menuBarLyricsEnabled = "MenuBarLyricsEnabled"
    case combinedMenubarLyrics = "CombinedMenubarLyrics"
    case menuBarPlaybackControlsEnabled = "MenuBarPlaybackControlsEnabled"
    case menuBarHidesLyricsWhenPaused = "MenuBarHidesLyricsWhenPaused"
    case menuBarKaraokeProgressEnabled = "MenuBarKaraokeProgressEnabled"
    case touchBarLyricsEnabled = "TouchBarLyricsEnabled"
    // Filter
    case lyricsFilterEnabled = "LyricsFilterEnabled"
    // LyricsSources
    case artworkSimilarityBoostEnabled = "ArtworkSimilarityBoostEnabled"
    case playerLyricsSourceBoostEnabled = "PlayerLyricsSourceBoostEnabled"
    case highResolutionPanelArtworkEnabled = "HighResolutionPanelArtworkEnabled"
    // Lab
    case useSystemWideNowPlaying = "UseSystemWideNowPlaying"
    case writeToiTunesAutomatically = "WriteToiTunesAutomatically"
    case writeiTunesWithTranslation = "WriteiTunesWithTranslation"
    case writeiTunesConvertToPlainLRC = "WriteiTunesConvertToPlainLRC"
}

extension SettingsBindingKey {
    /// Whether the preference is a colour, which a binding reads and writes
    /// as a keyed archive: bind it through `SecureColorUnarchiveTransformer`
    /// to get an `NSColor`.
    public var holdsArchivedColor: Bool {
        LegacySettingsKey.named[rawValue]?.holdsArchivedColor ?? false
    }
}
