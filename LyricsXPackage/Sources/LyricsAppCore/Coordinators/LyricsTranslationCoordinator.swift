import Combine
import Foundation
import LyricsFoundation
import LyricsSettings
import LyricsUtilities
import MusicPlayer

/// Coordinates automatic AI and System Translation runs for the lyrics on
/// screen, deferring paid AI requests until the automatic search's priority
/// replacement window closes and reusing translations from saved library copies.
public final class LyricsTranslationCoordinator {
    @Dependency(\.settingsSnapshot) private var settingsSnapshot

    /// The languages system translation found missing for the lyrics on screen.
    /// Set on `DispatchQueue.lyricsDisplay`.
    @Published public private(set) var systemTranslationLanguagePairToDownload: SystemTranslationLanguagePair?

    private let aiLyricsTranslator: OpenAICompatibleLyricsTranslator
    private let userDefaults: UserDefaults
    private let currentTrack: () -> MusicTrack?
    private let currentLyrics: () -> Lyrics?
    private let applyTranslatedLyrics: (Lyrics) -> Void

    private var lyricsTranslationTask: Task<Void, Never>?
    private var lastLyricsTranslationKey: String?
    /// Whether, and until when, the automatic search may still replace lyrics
    /// on screen. Confined to `DispatchQueue.lyricsDisplay`.
    private var automaticLyricsReplacementWindow = AutomaticLyricsReplacementWindow()
    private var deferredLyricsTranslationStart: DispatchWorkItem?

    private var observations = Set<AnyCancellable>()

    /// What one translation run is asked to do, read from preferences.
    public enum TranslationRequest: Equatable {
        case ai(AILyricsTranslationConfiguration)
        case system(targetLanguage: String)

        public var targetLanguage: String {
            switch self {
            case .ai(let configuration):
                return configuration.targetLanguage
            case .system(let targetLanguage):
                return targetLanguage
            }
        }

        public var settingsKey: String {
            switch self {
            case .ai(let configuration):
                return [
                    "ai",
                    configuration.endpoint.absoluteString,
                    configuration.model,
                    configuration.targetLanguage,
                    configuration.prompt,
                ].joined(separator: "|")
            case .system(let targetLanguage):
                return ["system", targetLanguage].joined(separator: "|")
            }
        }
    }

    private struct TranslationOutcome {
        let translations: [Int: String]
        let failedLineCount: Int
        let failure: Error?
        var languagePairToDownload: SystemTranslationLanguagePair?
    }

    public init(
        aiLyricsTranslator: OpenAICompatibleLyricsTranslator = OpenAICompatibleLyricsTranslator(),
        userDefaults: UserDefaults = defaults,
        currentTrack: @escaping () -> MusicTrack?,
        currentLyrics: @escaping () -> Lyrics?,
        applyTranslatedLyrics: @escaping (Lyrics) -> Void
    ) {
        self.aiLyricsTranslator = aiLyricsTranslator
        self.userDefaults = userDefaults
        self.currentTrack = currentTrack
        self.currentLyrics = currentLyrics
        self.applyTranslatedLyrics = applyTranslatedLyrics
    }

    /// Subscribes to translation preference changes so updated engine/model/prompt
    /// settings immediately re-translate the lyrics on screen.
    public func startObservingSettings() {
        settingsSnapshot.changes(
            of: \.translation.lyricsTranslationEngine,
            \.translation.aiLyricsTranslationEndpoint,
            \.translation.aiLyricsTranslationModel,
            \.translation.lyricsTranslationTargetLanguage,
            \.translation.aiLyricsTranslationPrompt
        )
        .receive(on: DispatchQueue.lyricsDisplay)
        .sink { [weak self] in
            guard let self else { return }
            self.lastLyricsTranslationKey = nil
            self.startTranslation(for: self.currentLyrics())
        }
        .store(in: &observations)
    }

    /// Resets the replacement window on track change. Must run on `DispatchQueue.lyricsDisplay`.
    public func resetForTrackChange() {
        cancelTranslation()
        automaticLyricsReplacementWindow.reset()
    }

    /// Records that a search has started. Must run on `DispatchQueue.lyricsDisplay`.
    public func noteSearchStarted(identifier: UUID, isAutomatic: Bool) {
        automaticLyricsReplacementWindow.searchStarted(identifier: identifier, isAutomatic: isAutomatic)
        if isAutomatic {
            lastLyricsTranslationKey = nil
            startTranslation(for: currentLyrics())
        }
    }

    /// Records that the automatic search showed its first result and may replace
    /// it until `closingDate`. Callable from `@MainActor`.
    @MainActor
    public func noteAutomaticSearchShowedFirstResult(identifier: UUID, closingAt closingDate: Date) {
        performOnLyricsDisplayQueue {
            automaticLyricsReplacementWindow.firstResultShown(bySearch: identifier, closingAt: closingDate)
            startTranslation(for: currentLyrics())
        }
    }

    /// Records that the automatic search finished. Callable from `@MainActor`.
    @MainActor
    public func noteAutomaticSearchEnded(identifier: UUID) {
        performOnLyricsDisplayQueue {
            automaticLyricsReplacementWindow.searchEnded(identifier: identifier)
            startTranslation(for: currentLyrics())
        }
    }

    /// Exposes the replacement window decision at `date` for testing.
    public func replacementWindowDecision(at date: Date) -> AutomaticLyricsReplacementWindow.TranslationStart {
        automaticLyricsReplacementWindow.translationStart(at: date)
    }

    /// Stops any in-flight or deferred translation and forgets the last run key.
    public func cancelTranslation() {
        lyricsTranslationTask?.cancel()
        lyricsTranslationTask = nil
        deferredLyricsTranslationStart?.cancel()
        deferredLyricsTranslationStart = nil
        lastLyricsTranslationKey = nil
        systemTranslationLanguagePairToDownload = nil
    }

    /// Translates the lyrics on screen again, as if they had just arrived.
    public func retryTranslation() {
        performOnLyricsDisplayQueue {
            lastLyricsTranslationKey = nil
            lyricsTranslationTask?.cancel()
            startTranslation(for: currentLyrics())
        }
    }

    /// Evaluates the configured translation request from current preferences.
    public func resolvedTranslationRequest() throws -> TranslationRequest? {
        let translationSettings = settingsSnapshot.current.translation
        let targetLanguage = translationSettings.resolvedLyricsTranslationTargetLanguage
        switch translationSettings.resolvedLyricsTranslationEngine {
        case .off:
            return nil
        case .ai:
            return .ai(try AILyricsTranslationPolicy.configuration(
                endpoint: translationSettings.aiLyricsTranslationEndpoint,
                model: translationSettings.aiLyricsTranslationModel,
                targetLanguage: targetLanguage,
                prompt: translationSettings.aiLyricsTranslationPrompt
            ))
        case .system:
            guard let targetLanguage = AILyricsTranslationPolicy.normalizedLanguageIdentifier(targetLanguage) else {
                throw AILyricsTranslationError.invalidTargetLanguage
            }
            return .system(targetLanguage: targetLanguage)
        }
    }

    /// Starts or defers translation for `lyrics`. Must run on `DispatchQueue.lyricsDisplay`.
    public func startTranslation(for lyrics: Lyrics?) {
        guard settingsSnapshot.current.translation.resolvedLyricsTranslationEngine != .off else {
            cancelTranslation()
            return
        }
        guard let lyrics, let track = currentTrack() else {
            cancelTranslation()
            if userDefaults[.lyricsTranslationStatus] == inProgressStatus {
                userDefaults[.lyricsTranslationStatus] = ""
            }
            return
        }

        let request: TranslationRequest
        do {
            guard let preferredRequest = try resolvedTranslationRequest() else {
                cancelTranslation()
                return
            }
            request = preferredRequest
        } catch {
            cancelTranslation()
            userDefaults[.lyricsTranslationStatus] = settingsSnapshot.current.translation.resolvedLyricsTranslationEngine == .ai
                ? NSLocalizedString(
                    "AI translation settings are incomplete or invalid.",
                    comment: "Status for AI lyric translation when its configuration is invalid."
                )
                : NSLocalizedString(
                    "The target language must be a language tag, such as zh-Hans or ja.",
                    comment: "Status for lyrics translation when the target language is not a valid language tag."
                )
            return
        }

        let sourceFingerprint = LyricsSearchCoordinator.contentFingerprint(for: lyrics)
        let translationKey = [track.id, sourceFingerprint, request.settingsKey].joined(separator: "|")
        guard lastLyricsTranslationKey != translationKey else { return }
        lyricsTranslationTask?.cancel()
        lyricsTranslationTask = nil
        deferredLyricsTranslationStart?.cancel()
        deferredLyricsTranslationStart = nil
        systemTranslationLanguagePairToDownload = nil

        guard AILyricsTranslationPolicy.shouldTranslate(
            lyrics: lyrics,
            sourceLanguage: lyrics.metadata.language,
            targetLanguage: request.targetLanguage
        ) else {
            lastLyricsTranslationKey = translationKey
            userDefaults[.lyricsTranslationStatus] = NSLocalizedString(
                "No untranslated lines need this target language.",
                comment: "Status shown when lyrics are already in the AI translation target language."
            )
            return
        }
        userDefaults[.lyricsTranslationStatus] = inProgressStatus

        if case .ai = request {
            switch automaticLyricsReplacementWindow.translationStart(at: Date()) {
            case .now:
                break
            case .at(let closingDate):
                deferTranslation(until: closingDate)
                return
            case .afterTheSearchShowsAResult:
                return
            }
        }
        lastLyricsTranslationKey = translationKey

        let trackIdentifier = track.id
        let translationSource = Lyrics(
            lines: lyrics.lines,
            idTags: lyrics.idTags,
            metadata: lyrics.metadata
        )
        lyricsTranslationTask = Task { [weak self] in
            guard let self else { return }
            let savedTranslations = self.savedTranslations(
                for: translationSource,
                targetLanguage: request.targetLanguage
            )
            let requestSource = savedTranslations.isEmpty
                ? translationSource
                : (try? AILyricsTranslationPolicy.applying(
                    savedTranslations,
                    to: translationSource,
                    targetLanguage: request.targetLanguage
                )) ?? translationSource

            do {
                guard let outcome = try await self.translate(
                    requestSource,
                    savedTranslations: savedTranslations,
                    with: request
                ) else {
                    return
                }
                try Task.checkCancellation()
                performOnLyricsDisplayQueue { [weak self] in
                    guard let self,
                          self.currentTrack()?.id == trackIdentifier,
                          (try? self.resolvedTranslationRequest()) == request,
                          let displayedLyrics = self.currentLyrics(),
                          displayedLyrics === lyrics,
                          LyricsSearchCoordinator.contentFingerprint(for: displayedLyrics) == sourceFingerprint else {
                        return
                    }
                    self.systemTranslationLanguagePairToDownload = outcome.languagePairToDownload
                    guard !outcome.translations.isEmpty else {
                        if outcome.failedLineCount == 0 {
                            self.userDefaults[.lyricsTranslationStatus] = NSLocalizedString(
                                "No untranslated lines need this target language.",
                                comment: "Status shown when lyrics are already in the AI translation target language."
                            )
                        } else {
                            self.reportFailure(outcome.failure)
                        }
                        return
                    }

                    let translatedLyrics: Lyrics
                    do {
                        translatedLyrics = try AILyricsTranslationPolicy.applying(
                            outcome.translations,
                            to: displayedLyrics,
                            targetLanguage: request.targetLanguage
                        )
                    } catch {
                        self.reportFailure(error)
                        return
                    }

                    translatedLyrics.metadata.needsPersist = true
                    self.applyTranslatedLyrics(translatedLyrics)
                    if translatedLyrics.persist() {
                        if let languagePairToDownload = outcome.languagePairToDownload {
                            self.userDefaults[.lyricsTranslationStatus] = SystemLyricsTranslationError
                                .languagesNotDownloaded(languagePairToDownload)
                                .statusDescription
                        } else {
                            self.userDefaults[.lyricsTranslationStatus] = outcome.failedLineCount == 0
                                ? NSLocalizedString(
                                    "Lyrics translated.",
                                    comment: "Status shown when all eligible lyric lines were translated."
                                )
                                : String(
                                    format: NSLocalizedString(
                                        "Translated %d lines; %d lines could not be translated.",
                                        comment: "Status shown when AI lyric translation was partially successful."
                                    ),
                                    outcome.translations.count,
                                    outcome.failedLineCount
                                )
                        }
                    } else {
                        self.userDefaults[.lyricsTranslationStatus] = NSLocalizedString(
                            "Translations are displayed but could not be saved.",
                            comment: "Status shown when translated lyrics could not be persisted."
                        )
                    }
                }
            } catch is CancellationError {
                return
            } catch let error as URLError where error.code == .cancelled {
                return
            } catch {
                guard !Task.isCancelled else { return }
                reportFailure(error)
            }
        }
    }

    private var inProgressStatus: String {
        NSLocalizedString(
            "Translating lyrics…",
            comment: "Status shown while AI lyric translation is in progress."
        )
    }

    private func reportFailure(_ failure: Error?) {
        guard let failure else {
            userDefaults[.lyricsTranslationStatus] = NSLocalizedString(
                "Translation failed; existing lyrics were kept.",
                comment: "Status shown when AI lyric translation fails."
            )
            return
        }
        if let failure = failure as? SystemLyricsTranslationError {
            userDefaults[.lyricsTranslationStatus] = failure.statusDescription
            return
        }
        userDefaults[.lyricsTranslationStatus] = String(
            format: NSLocalizedString(
                "Translation failed; existing lyrics were kept. %@",
                comment: "Status shown when AI lyric translation fails; %@ says what failed, such as the HTTP status the endpoint answered."
            ),
            OpenAICompatibleLyricsTranslator.failureDescription(for: failure)
        )
    }

    private func deferTranslation(until deadline: Date) {
        let start = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.startTranslation(for: self.currentLyrics())
        }
        deferredLyricsTranslationStart = start
        DispatchQueue.lyricsDisplay.asyncAfter(
            deadline: .now() + max(deadline.timeIntervalSinceNow, 0),
            execute: start
        )
    }

    private func aiLyricsTranslationAPIKey(for endpoint: URL) async -> String? {
        for attempt in 0 ..< 3 {
            do {
                let apiKey = try AILyricsTranslationCredentialStore.apiKey(for: endpoint)
                guard !Task.isCancelled else { return nil }
                if apiKey == nil {
                    userDefaults[.lyricsTranslationStatus] = NSLocalizedString(
                        "Add an API key in AI translation settings.",
                        comment: "Status shown when no API key is stored for AI lyric translation."
                    )
                }
                return apiKey
            } catch let error as AILyricsTranslationCredentialError where error.isTransient {
                guard attempt < 2 else {
                    guard !Task.isCancelled else { return nil }
                    userDefaults[.lyricsTranslationStatus] = NSLocalizedString(
                        "The keychain is temporarily unavailable; translation can be retried later.",
                        comment: "Status for a temporary Keychain failure during AI translation."
                    )
                    return nil
                }
                do {
                    try await Task.sleep(nanoseconds: UInt64(250_000_000 * (1 << attempt)))
                } catch {
                    return nil
                }
            } catch {
                guard !Task.isCancelled else { return nil }
                userDefaults[.lyricsTranslationStatus] = NSLocalizedString(
                    "The saved API key could not be read. Check its access in Keychain.",
                    comment: "Status for a permanent Keychain failure during AI translation."
                )
                return nil
            }
        }
        return nil
    }

    private func savedTranslations(for lyrics: Lyrics, targetLanguage: String) -> [Int: String] {
        guard let destination = lyrics.persistDestination,
              destination.fileURL != lyrics.metadata.localURL else {
            return [:]
        }
        let securityScopedDirectoryURL = destination.securityScopedDirectoryURL
        if let securityScopedDirectoryURL, !securityScopedDirectoryURL.startAccessingSecurityScopedResource() {
            return [:]
        }
        defer {
            securityScopedDirectoryURL?.stopAccessingSecurityScopedResource()
        }
        guard let contents = try? String(contentsOf: destination.fileURL, encoding: .utf8),
              let savedLyrics = Lyrics(contents) else {
            return [:]
        }
        return AILyricsTranslationPolicy.savedTranslations(
            in: savedLyrics,
            for: lyrics,
            targetLanguage: targetLanguage
        )
    }

    private func translate(
        _ lyrics: Lyrics,
        savedTranslations: [Int: String],
        with request: TranslationRequest
    ) async throws -> TranslationOutcome? {
        let linesToRequest = AILyricsTranslationPolicy.translationInputLines(
            lyrics: lyrics,
            targetLanguage: request.targetLanguage
        )
        guard !linesToRequest.isEmpty else {
            return TranslationOutcome(translations: savedTranslations, failedLineCount: 0, failure: nil)
        }
        switch request {
        case .ai(let configuration):
            guard let apiKey = await aiLyricsTranslationAPIKey(for: configuration.endpoint) else {
                return nil
            }
            let result = try await aiLyricsTranslator.translate(
                lyrics: lyrics,
                configuration: configuration,
                apiKey: apiKey
            )
            return TranslationOutcome(
                translations: savedTranslations.merging(result.translations) { _, new in new },
                failedLineCount: result.failedLineCount,
                failure: result.failure
            )
        case .system(let targetLanguage):
            guard #available(macOS 26.0, *) else {
                return nil
            }
            let result = try await SystemLyricsTranslator().translate(
                lyrics: lyrics,
                lyricsLanguage: lyrics.metadata.language,
                targetLanguage: targetLanguage
            )
            return TranslationOutcome(
                translations: savedTranslations.merging(result.translations) { _, new in new },
                failedLineCount: result.failedLineCount,
                failure: result.failure,
                languagePairToDownload: result.languagePairToDownload
            )
        }
    }
}
