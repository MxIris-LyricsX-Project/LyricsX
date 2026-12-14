import Foundation
import LyricsXFoundation
import LyricsXSettings

/// Whether this Mac can run system translation: the Translation framework's
/// session for contexts without UI, `init(installedSource:target:)`, is public
/// from macOS 26.
var isSystemLyricsTranslationAvailable: Bool {
    if #available(macOS 26.0, *) {
        return true
    }
    return false
}

extension Settings.Translation {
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
