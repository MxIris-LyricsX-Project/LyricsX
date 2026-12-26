import Foundation
import OSToolbox

/// Copies the preferences an earlier build kept in `UserDefaults` into the
/// settings model, once: the first launch that finds no `Settings.json`.
///
/// It reads the app's persistent domain only — what the user set — so a value
/// that was merely registered as a default is never fixed into the file as if
/// someone had chosen it. A field the user never set keeps the model's
/// default. Nothing is written back to `UserDefaults`: the old values stay for
/// a downgrade.
@Loggable
enum SettingsMigration {
    struct Outcome: Sendable, Equatable {
        /// The keys whose values were copied, in ``LegacySettingsKey/all`` order.
        var copiedKeys: [String] = []
        /// The keys whose values were of a type their field cannot take; those
        /// fields keep their defaults.
        var skippedKeys: [String] = []
    }

    /// Copies every moved key `domain` holds into `snapshot`.
    ///
    /// - Parameters:
    ///   - domain: what `persistentDomain(forName:)` returned for the app's
    ///     domain.
    ///   - logSkippedValue: told of each value skipped for its type; logs it.
    static func migrate(
        domain: [String: Any],
        into snapshot: inout SettingsSnapshot,
        logSkippedValue: (_ key: String, _ storedValue: Any) -> Void = logSkippedValue
    ) -> Outcome {
        var outcome = Outcome()
        for key in LegacySettingsKey.all {
            guard let storedValue = domain[key.name] else { continue }
            if key.migrate(storedValue, &snapshot) {
                outcome.copiedKeys.append(key.name)
            } else {
                outcome.skippedKeys.append(key.name)
                logSkippedValue(key.name, storedValue)
            }
        }
        snapshot.translation.lyricsTranslationEngine = translationEngine(
            storedValue: domain[legacyTranslationEngineKey] as? String,
            legacyAITranslationEnabled: (domain[legacyAITranslationEnabledKey] as? NSNumber)?.boolValue
        )
        return outcome
    }

    static func logSkippedValue(key: String, storedValue: Any) {
        #log(.error, "Skipped \(key, privacy: .public): a \(String(describing: type(of: storedValue)), privacy: .public) is not what this setting holds; it keeps its default.")
    }

    // MARK: - The translation engine

    static let legacyTranslationEngineKey = "LyricsTranslationEngine"

    /// The switch the engine choice replaced. It stays in `UserDefaults` and is
    /// no longer written; the migration reads it once, to pin the engine.
    static let legacyAITranslationEnabledKey = "AILyricsTranslationEnabled"

    /// The raw values of `LyricsTranslationEngine`, which lives in
    /// `LyricsTranslation`. This module does not depend on that one — it would
    /// bring LyricsKit and MusicPlayer into the settings — so a test keeps the
    /// two lists the same.
    static let translationEngineRawValues: Set<String> = ["off", "system", "ai"]

    /// The engine to store, by the rule
    /// `LyricsTranslationEnginePolicy.engine(storedValue:legacyAITranslationEnabled:isSystemTranslationAvailable:)`
    /// applies: an engine the user chose stays; until one was chosen, the old
    /// AI switch decides — on is `ai`, off is `off`. A test holds the two
    /// rules to the same answer for every input.
    ///
    /// Whether System Translation is available is left to the reader, as it
    /// was: a stored `system` stays `system` on a Mac without it.
    ///
    /// - Returns: `nil` when neither was ever set, which every reader takes as
    ///   `off`.
    static func translationEngine(storedValue: String?, legacyAITranslationEnabled: Bool?) -> String? {
        if let storedValue, translationEngineRawValues.contains(storedValue) {
            return storedValue
        }
        guard let legacyAITranslationEnabled else { return nil }
        return legacyAITranslationEnabled ? "ai" : "off"
    }
}

/// What ``SettingsAccess/load(legacyDefaults:legacyDomainName:)`` did.
public enum SettingsLoadResult: Sendable, Equatable {
    /// `Settings.json` was read; nothing was migrated.
    case loaded
    /// There was no `Settings.json`: the values the user had set in
    /// `UserDefaults` were copied and the file written.
    ///
    /// - Parameter skippedKeys: keys whose stored values were of the wrong
    ///   type, so their settings kept their defaults.
    case migrated(copiedKeyCount: Int, skippedKeys: [String])
    /// `Settings.json` could not be read. It was moved aside, and the values
    /// in `UserDefaults` — the ones from before the update — migrated again.
    ///
    /// - Parameter movedTo: where the unreadable file was kept; `nil` when it
    ///   could not be moved (logged), or the settings are not kept in a file.
    case recoveredFromUnreadableFile(movedTo: URL?, copiedKeyCount: Int)
}
