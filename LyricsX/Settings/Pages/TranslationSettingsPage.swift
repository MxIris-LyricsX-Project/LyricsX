import AppKit
import Combine
import FoundationToolbox
import LyricsXFoundation
import LyricsXSettings
import SwiftUI
import UIFoundationSettingsUI

/// The Translation page: which translation the lyrics show, what translates
/// the lines that have none, into which language, and how that went.
///
/// It holds what the old Lab pane's lyrics translation box held. Which
/// engines can be picked, when "Configure…" works and when "Download…" shows
/// are `LyricsTranslationSettingsPolicy`'s, and the language fields' check is
/// `LanguageTagPolicy`'s; both are tested in the package. The status line
/// lives in `UserDefaults`, where `AppController` writes it from the lyrics
/// display queue.
///
/// System Translation's download prompt can only come from a SwiftUI view in
/// a window, so `SystemTranslationLanguageDownloaderView` sits behind the
/// form for as long as the page is open: outside the form, whose rows are
/// made only while they are on screen, so scrolling never takes it away.
@Loggable(subsystem: "com.JH.LyricsX.diagnostics", category: "TranslationSettingsPage")
struct TranslationSettingsPage: View {
    static var settingsPage: SettingsPage {
        SettingsPage(
            String(localized: "Translation", comment: "Title of the settings page for lyrics translation."),
            id: SettingsPageIdentifier.translation.rawValue,
            symbol: "translate"
        ) {
            TranslationSettingsPage()
        }
    }

    private enum LanguageField: Hashable {
        case displayLanguage
        case targetLanguage
    }

    @Setting(\.translation)
    private var translation

    @State
    private var model = TranslationSettingsPageModel()

    @FocusState
    private var focusedLanguageField: LanguageField?

    var body: some View {
        let isSystemTranslationAvailable = LyricsTranslationSettingsPolicy.isSystemTranslationAvailableOnThisSystem
        let controlStates = LyricsTranslationSettingsPolicy.controlStates(
            storedEngine: translation.lyricsTranslationEngine,
            languagePairToDownload: model.languagePairToDownload,
            isSystemTranslationAvailable: isSystemTranslationAvailable
        )
        SettingsForm {
            Section {
                TextField(
                    "Display language:",
                    text: $model.displayLanguageText,
                    prompt: Text("Most complete translation (e.g. zh-Hans)")
                )
                .focused($focusedLanguageField, equals: .displayLanguage)
                .onSubmit { commit(.displayLanguage) }
                .help("A language tag such as zh-Hans or ja. Blank shows the translation that covers the most lines.")
            }

            Section {
                LabeledContent("Translation:") {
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
                }
                TextField(
                    "Target language:",
                    text: $model.targetLanguageText,
                    // The default that a blank field stands for.
                    prompt: Text(verbatim: AILyricsTranslationPolicy.defaultTargetLanguage)
                )
                .focused($focusedLanguageField, equals: .targetLanguage)
                .onSubmit { commit(.targetLanguage) }
                .help("A language tag such as zh-Hans, zh-Hant or ja. Lines without a translation into it are translated into it.")
                // An empty row would leave a blank line in the section.
                if !model.status.isEmpty || controlStates.languagePairToDownload != nil {
                    statusRow(languagePairToDownload: controlStates.languagePairToDownload)
                }
            }
        }
        .background {
            if #available(macOS 26.0, *), let downloader = model.systemTranslationLanguageDownloader {
                SystemTranslationLanguageDownloaderView(downloader: downloader)
                    .onAppear {
                        #log(.debug, "The System Translation language downloader is in the page's view tree.")
                    }
                    .onDisappear {
                        #log(.debug, "The System Translation language downloader left the page's view tree.")
                    }
            }
        }
        .sheet(isPresented: $model.isShowingAITranslationSettings) {
            AITranslationSettingsSheet(onSave: model.aiTranslationSettingsSaved)
        }
        .onAppear(perform: model.start)
        // The old fields stored their language when editing ended: on Return,
        // and when the field lost focus or the pane or its window went away.
        .onChange(of: focusedLanguageField) { previousField, _ in
            if let previousField {
                commit(previousField)
            }
        }
        .onDisappear {
            storePendingEdits()
            model.stopConnectionTest()
        }
        // The page stays in the window while it is closed, so closing the
        // window does what leaving the page does; the old pane cancelled the
        // connection test then too.
        .onSettingsWindowClose {
            storePendingEdits()
            model.stopConnectionTest()
        }
    }

    private func storePendingEdits() {
        commit(.displayLanguage)
        commit(.targetLanguage)
    }

    /// One line, truncating, with the whole message in the tooltip: a
    /// wrapping status would make the section grow and shrink with every
    /// message.
    private func statusRow(languagePairToDownload: SystemTranslationLanguagePair?) -> some View {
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

    /// Nothing before the page's model has read the stored languages.
    private func commit(_ field: LanguageField) {
        guard model.isStarted else { return }
        switch field {
        case .displayLanguage:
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
        case .targetLanguage:
            switch LanguageTagPolicy.entry(for: model.targetLanguageText) {
            case .blank:
                // Blank stands for the default the placeholder shows.
                translation.lyricsTranslationTargetLanguage = LyricsXSettings.Settings.Translation.default.lyricsTranslationTargetLanguage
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
}

/// What the Translation page keeps besides the settings model: the language
/// fields' text while it is edited, the status line, the languages System
/// Translation waits on, the downloader, and the AI connection test.
@MainActor
@Observable
final class TranslationSettingsPageModel {
    var displayLanguageText = ""

    var targetLanguageText = ""

    /// `AppController`'s translation status, kept in `UserDefaults`.
    private(set) var status = ""

    /// Whether `start()` has read the settings and begun following the
    /// status, the languages to download and the downloader.
    @ObservationIgnored
    private(set) var isStarted = false

    /// `AppController.systemTranslationLanguagePairToDownload` as last
    /// delivered on the main queue; the controller sets it on the lyrics
    /// display queue, so the page never reads it there.
    private(set) var languagePairToDownload: SystemTranslationLanguagePair?

    /// While the system's download prompt is up.
    private(set) var isDownloading = false

    /// While "Configure…" shows the AI translation settings.
    var isShowingAITranslationSettings = false

    /// A `SystemTranslationLanguageDownloader` from macOS 26, untyped here
    /// because a stored property cannot have a type that is not always there.
    /// Made by `start()`, so observed: the page mounts it once it is there.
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
    /// follows the status and the languages to download — once, when the page
    /// first appears.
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
        // Key-value observing, which also hears the writes AppController
        // makes on the lyrics display queue.
        statusObservation = defaults.publisher(for: .lyricsTranslationStatus)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.status = defaults[.lyricsTranslationStatus]
                }
            }
        languagePairToDownloadObservation = AppController.shared.$systemTranslationLanguagePairToDownload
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

    /// Shows the AI translation settings over the page.
    func configureAITranslation() {
        isShowingAITranslationSettings = true
    }

    /// Once the AI translation settings are stored: translates the lyrics on
    /// screen again and, for "Save and Test", tests the connection, which the
    /// status line reports.
    func aiTranslationSettingsSaved(_ save: AILyricsTranslationSettingsSave) {
        AppController.shared.retryLyricsTranslation()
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
            AppController.shared.retryLyricsTranslation()
        }
    }
}
