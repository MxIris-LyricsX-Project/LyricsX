import Foundation
import LyricsFoundation
import LyricsSettings

/// Whether this Mac can run system translation: the Translation framework's
/// session for contexts without UI, `init(installedSource:target:)`, is public
/// from macOS 26.
public var isSystemLyricsTranslationAvailable: Bool {
    LyricsTranslationSettingsPolicy.isSystemTranslationAvailableOnThisSystem
}

public extension Settings.Translation {
    /// The engine that translates lyrics. An engine never chosen is off: the
    /// settings migration already turned the AI switch it replaced into an
    /// engine.
    var resolvedLyricsTranslationEngine: LyricsTranslationEngine {
        return LyricsTranslationEnginePolicy.engine(
            storedValue: lyricsTranslationEngine,
            legacyAITranslationEnabled: false,
            isSystemTranslationAvailable: isSystemLyricsTranslationAvailable
        )
    }

    /// The language either engine translates into, with the default filled in.
    var resolvedLyricsTranslationTargetLanguage: String {
        return AILyricsTranslationPolicy.resolvedTargetLanguage(lyricsTranslationTargetLanguage)
    }
}
