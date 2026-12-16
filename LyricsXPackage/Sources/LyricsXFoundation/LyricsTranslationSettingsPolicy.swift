import Foundation

/// What the Translation settings page shows of the engine choice.
public struct LyricsTranslationControlStates: Equatable, Sendable {
    /// The engine the menu shows as selected.
    public var selectedEngine: LyricsTranslationEngine
    /// "Configure…", which opens the AI translation settings.
    public var isConfigureEnabled: Bool
    /// The languages "Download…" asks the system for; `nil` hides the button.
    public var languagePairToDownload: SystemTranslationLanguagePair?

    public init(
        selectedEngine: LyricsTranslationEngine,
        isConfigureEnabled: Bool,
        languagePairToDownload: SystemTranslationLanguagePair?
    ) {
        self.selectedEngine = selectedEngine
        self.isConfigureEnabled = isConfigureEnabled
        self.languagePairToDownload = languagePairToDownload
    }
}

/// The rules of the Translation settings page's engine menu, "Configure…"
/// and "Download…".
///
/// System Translation needs macOS 26, where the Translation framework's
/// session for contexts without UI became public. Below it the menu still
/// lists the engine, but it cannot be picked, a stored choice of it reads as
/// off — as `LyricsTranslationEnginePolicy` runs it — and nothing offers to
/// download its languages.
public enum LyricsTranslationSettingsPolicy {
    /// Whether this Mac can run System Translation.
    public static var isSystemTranslationAvailableOnThisSystem: Bool {
        if #available(macOS 26.0, *) {
            true
        } else {
            false
        }
    }

    /// Whether the menu lets the user pick `engine`, given whether the system
    /// runs System Translation at all (`isSystemTranslationAvailableOnThisSystem`,
    /// passed in so that both sides of the gate can be tested on one system).
    public static func isSelectable(_ engine: LyricsTranslationEngine, isSystemTranslationAvailable: Bool) -> Bool {
        engine != .system || isSystemTranslationAvailable
    }

    /// What the page shows for the stored engine choice
    /// (`Settings.Translation.lyricsTranslationEngine`) and the languages
    /// `AppController` found missing for the lyrics on screen.
    ///
    /// "Configure…" belongs to AI translation. "Download…" shows only while
    /// System Translation is the engine and waits on languages: the controller
    /// keeps the pair until other lyrics arrive, whichever engine runs.
    public static func controlStates(
        storedEngine: String?,
        languagePairToDownload: SystemTranslationLanguagePair?,
        isSystemTranslationAvailable: Bool
    ) -> LyricsTranslationControlStates {
        let engine = LyricsTranslationEnginePolicy.engine(
            storedValue: storedEngine,
            // The settings migration already turned the old AI switch into an
            // engine, so an engine never chosen is off.
            legacyAITranslationEnabled: false,
            isSystemTranslationAvailable: isSystemTranslationAvailable
        )
        return LyricsTranslationControlStates(
            selectedEngine: engine,
            isConfigureEnabled: engine == .ai,
            languagePairToDownload: engine == .system ? languagePairToDownload : nil
        )
    }
}
