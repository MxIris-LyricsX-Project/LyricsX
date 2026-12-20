import AppKit
import Combine
import LyricsAppCore
import LyricsFoundation
import LyricsSettings
import SwiftUI
import UIFoundationSettingsUI

/// The lyrics translation controls both window styles lay out: which
/// translation the lyrics show, what translates the lines that have none, into
/// which language, and how that went. They share a
/// `TranslationSettingsPageModel`, which the layout keeps and starts.
///
/// Which engines can be picked, when "Configure…" works and when "Download…"
/// shows are `LyricsTranslationSettingsPolicy`'s, and the language fields'
/// check is `LanguageTagPolicy`'s; both are tested in the package. The status
/// line lives in `UserDefaults`, where `LyricsTranslationCoordinator` writes it
/// from the lyrics display queue.
///
/// Each language field stores its language when editing ends, as the old
/// fields did: on Return, and when it loses focus, goes away or the settings
/// window closes. The labels are the layout's.
enum TranslationSettingsControls {
    /// The language whose translation the lyrics show; blank shows the
    /// translation that covers the most lines.
    struct DisplayLanguageField<Label: View>: View {
        @Bindable
        var model: TranslationSettingsPageModel

        @Setting(\.translation)
        private var translation

        @FocusState
        private var isFocused: Bool

        private let label: Label

        init(model: TranslationSettingsPageModel, @ViewBuilder label: () -> Label) {
            self.model = model
            self.label = label()
        }

        var body: some View {
            TextField(text: $model.displayLanguageText, prompt: Text("Most complete translation (e.g. zh-Hans)")) {
                label
            }
            .focused($isFocused)
            .onSubmit(commit)
            .help("A language tag such as zh-Hans or ja. Blank shows the translation that covers the most lines.")
            .onChange(of: isFocused) { _, isFocused in
                if !isFocused {
                    commit()
                }
            }
            .onDisappear(perform: commit)
            .onSettingsWindowClose(perform: commit)
        }

        /// Nothing before the model has read the stored languages.
        private func commit() {
            guard model.isStarted else { return }
            switch LanguageTagPolicy.entry(for: model.displayLanguageText) {
            case .blank:
                translation.preferredLyricsTranslationLanguage = nil
                model.displayLanguageText = ""
            case .languageTag(let languageTag):
                translation.preferredLyricsTranslationLanguage = languageTag
                model.displayLanguageText = languageTag
            case .invalid:
                model.displayLanguageText = translation.preferredLyricsTranslationLanguage ?? ""
                model.showStatus(String(localized: "Display language must be a valid language tag, such as zh-Hans or ja."))
            }
        }
    }

    /// The engine that translates the lines without a translation, and the
    /// button that opens the AI translation settings. The menu's label is the
    /// layout's; the menu keeps "Translation:" for accessibility.
    struct EnginePicker: View {
        @Bindable
        var model: TranslationSettingsPageModel

        @Setting(\.translation)
        private var translation

        var body: some View {
            let isSystemTranslationAvailable = LyricsTranslationSettingsPolicy.isSystemTranslationAvailableOnThisSystem
            let controlStates = LyricsTranslationSettingsPolicy.controlStates(
                storedEngine: translation.lyricsTranslationEngine,
                languagePairToDownload: model.languagePairToDownload,
                isSystemTranslationAvailable: isSystemTranslationAvailable
            )
            HStack {
                Picker("Translation:", selection: engineSelection(isSystemTranslationAvailable: isSystemTranslationAvailable)) {
                    ForEach(LyricsTranslationEngine.allCases, id: \.self) { engine in
                        engineTitle(engine, isSystemTranslationAvailable: isSystemTranslationAvailable)
                            .tag(engine)
                            .disabled(
                                !LyricsTranslationSettingsPolicy.isSelectable(
                                    engine,
                                    isSystemTranslationAvailable: isSystemTranslationAvailable
                                )
                            )
                    }
                }
                .labelsHidden()
                .fixedSize()
                Button("Configure…", action: model.configureAITranslation)
                    .disabled(!controlStates.isConfigureEnabled)
            }
            .sheet(isPresented: $model.isShowingAITranslationSettings) {
                AITranslationSettingsSheet(onSave: model.aiTranslationSettingsSaved)
            }
        }

        private func engineTitle(_ engine: LyricsTranslationEngine, isSystemTranslationAvailable: Bool) -> Text {
            switch engine {
            case .off:
                return Text("Off")
            case .system:
                guard isSystemTranslationAvailable else {
                    return Text("System Translation") + Text(verbatim: " (") + Text("Requires macOS 26 or later") + Text(verbatim: ")")
                }
                return Text("System Translation")
            case .ai:
                return Text("AI (OpenAI-compatible)")
            }
        }

        private func engineSelection(isSystemTranslationAvailable: Bool) -> Binding<LyricsTranslationEngine> {
            Binding {
                LyricsTranslationSettingsPolicy.controlStates(
                    storedEngine: translation.lyricsTranslationEngine,
                    languagePairToDownload: nil,
                    isSystemTranslationAvailable: isSystemTranslationAvailable
                ).selectedEngine
            } set: { engine in
                guard LyricsTranslationSettingsPolicy.isSelectable(engine, isSystemTranslationAvailable: isSystemTranslationAvailable),
                      engine != translation.resolvedLyricsTranslationEngine else {
                    return
                }
                // What the previous engine reported is about that engine. Replaced
                // before the switch is stored, so whatever the new engine reports —
                // it starts on the change, on another queue — lands after it.
                model.showStatus(engine == .off ? String(localized: "Lyrics translation is off.") : "")
                translation.lyricsTranslationEngine = engine.rawValue
            }
        }
    }

    /// The language lines without a translation into it are translated into;
    /// blank stands for the default the placeholder shows.
    struct TargetLanguageField<Label: View>: View {
        @Bindable
        var model: TranslationSettingsPageModel

        @Setting(\.translation)
        private var translation

        @FocusState
        private var isFocused: Bool

        private let label: Label

        init(model: TranslationSettingsPageModel, @ViewBuilder label: () -> Label) {
            self.model = model
            self.label = label()
        }

        var body: some View {
            TextField(
                text: $model.targetLanguageText,
                // The default that a blank field stands for.
                prompt: Text(verbatim: AILyricsTranslationPolicy.defaultTargetLanguage)
            ) {
                label
            }
            .focused($isFocused)
            .onSubmit(commit)
            .help("A language tag such as zh-Hans, zh-Hant or ja. Lines without a translation into it are translated into it.")
            .onChange(of: isFocused) { _, isFocused in
                if !isFocused {
                    commit()
                }
            }
            .onDisappear(perform: commit)
            .onSettingsWindowClose(perform: commit)
        }

        /// Nothing before the model has read the stored languages.
        private func commit() {
            guard model.isStarted else { return }
            switch LanguageTagPolicy.entry(for: model.targetLanguageText) {
            case .blank:
                // Blank stands for the default the placeholder shows.
                translation.lyricsTranslationTargetLanguage = LyricsSettings.Settings.Translation.default.lyricsTranslationTargetLanguage
                model.targetLanguageText = ""
            case .languageTag(let languageTag):
                translation.lyricsTranslationTargetLanguage = languageTag
                model.targetLanguageText = languageTag
            case .invalid:
                model.targetLanguageText = translation.lyricsTranslationTargetLanguage
                model.showStatus(String(localized: "The target language must be a language tag, such as zh-Hans or ja."))
            }
        }
    }

    /// How translation went, and the button that downloads the languages
    /// System Translation waits on; nothing while there is neither, since an
    /// empty row would leave a blank line.
    ///
    /// One line, truncating, with the whole message in the tooltip: a
    /// wrapping status would make the layout grow and shrink with every
    /// message.
    struct StatusRow: View {
        var model: TranslationSettingsPageModel

        @Setting(\.translation.lyricsTranslationEngine)
        private var storedEngine

        var body: some View {
            let languagePairToDownload = LyricsTranslationSettingsPolicy.controlStates(
                storedEngine: storedEngine,
                languagePairToDownload: model.languagePairToDownload,
                isSystemTranslationAvailable: LyricsTranslationSettingsPolicy.isSystemTranslationAvailableOnThisSystem
            ).languagePairToDownload
            if !model.status.isEmpty || languagePairToDownload != nil {
                HStack {
                    Text(verbatim: model.status)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .help(model.status)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let languagePairToDownload {
                        Button("Download…") {
                            model.downloadLanguages(languagePairToDownload)
                        }
                        .controlSize(.small)
                        .disabled(model.isDownloading)
                        .help(String(localized: "Download the languages for \(languagePairToDownload.localizedDescription)"))
                    }
                }
            }
        }
    }
}

/// What the translation controls share besides the settings model: the
/// language fields' text while it is edited, the status line, the languages
/// System Translation waits on, the downloader, and the AI connection test.
///
/// The layout that shows the controls keeps it, starts it when it appears,
/// mounts its downloader and stops its connection test when it goes away or
/// the window closes.
@MainActor
@Observable
final class TranslationSettingsPageModel {
    var displayLanguageText = ""

    var targetLanguageText = ""

    /// `LyricsTranslationCoordinator`'s translation status, kept in `UserDefaults`.
    private(set) var status = ""

    /// Whether `start()` has read the settings and begun following the
    /// status, the languages to download and the downloader.
    @ObservationIgnored
    private(set) var isStarted = false

    /// `LyricsTranslationCoordinator.systemTranslationLanguagePairToDownload`
    /// as last delivered on the main queue; the coordinator sets it on the
    /// lyrics display queue, so the controls never read it there.
    private(set) var languagePairToDownload: SystemTranslationLanguagePair?

    /// While the system's download prompt is up.
    private(set) var isDownloading = false

    /// While "Configure…" shows the AI translation settings.
    var isShowingAITranslationSettings = false

    /// A `SystemTranslationLanguageDownloader` from macOS 26, untyped here
    /// because a stored property cannot have a type that is not always there.
    /// Made by `start()`, so observed: the layout mounts it once it is there.
    private var systemTranslationLanguageDownloaderStorage: AnyObject?

    @available(macOS 26.0, *)
    var systemTranslationLanguageDownloader: SystemTranslationLanguageDownloader? {
        systemTranslationLanguageDownloaderStorage as? SystemTranslationLanguageDownloader
    }

    @ObservationIgnored
    private let aiLyricsTranslator = OpenAICompatibleLyricsTranslator()

    @ObservationIgnored
    private var aiConnectionTestTask: Task<Void, Never>?

    @ObservationIgnored
    private var statusObservation: AnyCancellable?

    @ObservationIgnored
    private var languagePairToDownloadObservation: AnyCancellable?

    /// Reads the stored languages and the status, makes the downloader and
    /// follows the status and the languages to download — once, when the
    /// layout first appears.
    func start() {
        guard !isStarted else { return }
        isStarted = true
        @Dependency(\.settings) var settings
        displayLanguageText = settings.translation.preferredLyricsTranslationLanguage ?? ""
        targetLanguageText = settings.translation.lyricsTranslationTargetLanguage
        status = defaults[.lyricsTranslationStatus]
        if #available(macOS 26.0, *) {
            systemTranslationLanguageDownloaderStorage = SystemTranslationLanguageDownloader()
        }
        // Key-value observing, which also hears the writes
        // `LyricsTranslationCoordinator` makes on the lyrics display queue.
        statusObservation = defaults.publisher(for: .lyricsTranslationStatus)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.status = defaults[.lyricsTranslationStatus]
                }
            }
        @Dependency(\.lyricsPlayback) var lyricsPlayback
        languagePairToDownloadObservation = lyricsPlayback.translation.$systemTranslationLanguagePairToDownload
            .receive(on: DispatchQueue.main)
            .sink { [weak self] languagePair in
                MainActor.assumeIsolated {
                    self?.languagePairToDownload = languagePair
                }
            }
    }

    func showStatus(_ message: String) {
        defaults[.lyricsTranslationStatus] = message
        status = message
    }

    /// Shows the AI translation settings over the settings window.
    func configureAITranslation() {
        isShowingAITranslationSettings = true
    }

    /// Once the AI translation settings are stored: translates the lyrics on
    /// screen again and, for "Save and Test", tests the connection, which the
    /// status line reports.
    func aiTranslationSettingsSaved(_ save: AILyricsTranslationSettingsSave) {
        @Dependency(\.lyricsPlayback) var lyricsPlayback
        lyricsPlayback.retryLyricsTranslation()
        if save.runsConnectionTest {
            testAITranslationConnection(configuration: save.configuration)
        }
    }

    func stopConnectionTest() {
        aiConnectionTestTask?.cancel()
        aiConnectionTestTask = nil
    }

    private func testAITranslationConnection(configuration: AILyricsTranslationConfiguration) {
        aiConnectionTestTask?.cancel()
        showStatus(String(localized: "Testing connection…"))
        let aiLyricsTranslator = aiLyricsTranslator
        aiConnectionTestTask = Task { @MainActor [weak self] in
            let outcome = await AILyricsTranslationConnectionTest.run(configuration: configuration) {
                try AILyricsTranslationCredentialStore.apiKey(for: configuration.endpoint)
            } testConnection: { configuration, apiKey in
                try await aiLyricsTranslator.testConnection(configuration: configuration, apiKey: apiKey)
            }
            guard let self else { return }
            switch outcome {
            case .succeeded:
                showStatus(String(localized: "Connection succeeded."))
            case .noAPIKey:
                showStatus(String(localized: "No API key is saved for this endpoint."))
            case .failed(let error):
                showStatus(OpenAICompatibleLyricsTranslator.failureDescription(for: error))
            case .cancelled:
                return
            }
        }
    }

    /// Puts up the system's prompt for `languagePair`'s languages; once they
    /// are downloaded, the lyrics on screen are translated again.
    func downloadLanguages(_ languagePair: SystemTranslationLanguagePair) {
        guard #available(macOS 26.0, *), let downloader = systemTranslationLanguageDownloader else {
            return
        }
        isDownloading = true
        downloader.requestDownload(of: languagePair) { [weak self] error in
            self?.isDownloading = false
            guard error == nil else {
                // Dismissed, or the download failed: the languages are still
                // missing, and the status says so again in those words.
                self?.showStatus(String(localized: "The languages for \(languagePair.localizedDescription) were not downloaded."))
                return
            }
            @Dependency(\.lyricsPlayback) var lyricsPlayback
            lyricsPlayback.retryLyricsTranslation()
        }
    }
}
