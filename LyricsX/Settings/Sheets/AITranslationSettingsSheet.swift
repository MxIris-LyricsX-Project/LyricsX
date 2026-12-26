import AppKit
import LyricsAppCore
import LyricsFoundation
import LyricsSettings
import SwiftUI
import UIFoundationSettingsUI

/// The AI translation settings, shown over the Translation page by
/// "Configure…": the endpoint, the model, the API key and the prompt.
///
/// What the fields mean and what saving does are
/// `AILyricsTranslationSettingsForm`'s, tested in the package: the key is
/// kept in the Keychain bound to the endpoint's host, a blank key field keeps
/// the saved key, and the default prompt is stored empty. The sheet stores
/// the settings, then hands the result to `onSave`, which translates the
/// lyrics on screen again and, for "Save and Test", tests the connection.
struct AITranslationSettingsSheet: View {
    /// Called once the settings are stored, as the sheet closes.
    let onSave: (AILyricsTranslationSettingsSave) -> Void

    @Setting(\.translation)
    private var translation

    @Environment(\.dismiss)
    private var dismiss

    @State
    private var form: AILyricsTranslationSettingsForm

    /// Why the last Save, or "Remove saved key", failed.
    @State
    private var problem: String?

    private let credentialStore = AILyricsTranslationCredentialStore.Keychain()

    init(onSave: @escaping (AILyricsTranslationSettingsSave) -> Void) {
        self.onSave = onSave
        let storedTranslation = Setting(\.translation).wrappedValue
        _form = State(initialValue: AILyricsTranslationSettingsForm(
            storedEndpoint: storedTranslation.aiLyricsTranslationEndpoint,
            storedModel: storedTranslation.aiLyricsTranslationModel,
            storedPrompt: storedTranslation.aiLyricsTranslationPrompt
        ))
    }

    var body: some View {
        VStack(spacing: 0) {
            SettingsForm {
                Section {
                    Text("Eligible lyric lines are sent to this endpoint for translation. The provider may charge for requests, and may keep what it receives.")
                        .foregroundStyle(.secondary)
                }

                Section {
                    TextField("Endpoint", text: $form.endpoint)
                } footer: {
                    helpText("The chat-completions URL that receives the lines. HTTPS is required, except for a loopback address such as http://localhost.")
                }

                Section {
                    TextField("Model", text: $form.model)
                } footer: {
                    helpText("The model name this endpoint expects, for example gpt-4o-mini.")
                }

                Section {
                    // A key is bound to its endpoint's host, so a blank field
                    // keeps a saved key only while the endpoint names the host
                    // that has one.
                    SecureField(
                        "API key",
                        text: $form.apiKey,
                        prompt: form.hasSavedAPIKey ? Text("Leave blank to keep the saved key") : Text("API key")
                    )
                    HStack {
                        Spacer()
                        Button("Remove saved key", action: removeSavedAPIKey)
                            .disabled(!form.hasSavedAPIKey)
                    }
                } footer: {
                    helpText("Kept in the Keychain and bound to this endpoint's host, so changing the host means saving the key again.")
                }

                Section {
                    VStack(alignment: .leading) {
                        Text("Prompt")
                        TextEditor(text: $form.prompt)
                            .font(.system(size: 11, design: .monospaced))
                            .frame(height: 130)
                    }
                } footer: {
                    helpText("$targetLanguage is replaced with the target language's name before the request is sent.")
                }
            }

            Divider()

            HStack(alignment: .firstTextBaseline, spacing: 12) {
                // Beside the buttons rather than under a field, so it is in
                // view however far the form is scrolled.
                if let problem {
                    Text(verbatim: problem)
                        .font(.callout)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Button("Cancel", role: .cancel) {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
                Button("Save and Test") {
                    save(runsConnectionTest: true)
                }
                Button("Save") {
                    save(runsConnectionTest: false)
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding(20)
        }
        .frame(width: 600, height: 620)
        .onAppear {
            form.checkSavedAPIKey(in: credentialStore)
        }
        .onChange(of: form.endpoint) {
            form.checkSavedAPIKey(in: credentialStore)
        }
    }

    private func helpText(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func removeSavedAPIKey() {
        do {
            try form.removeSavedAPIKey(from: credentialStore)
            // An earlier failure, of Save or of this, no longer holds.
            problem = nil
        } catch {
            problem = Self.message(for: error)
        }
    }

    private func save(runsConnectionTest: Bool) {
        let save: AILyricsTranslationSettingsSave
        do {
            save = try form.save(
                // Set on the Translation page, where it is shared with
                // System Translation.
                targetLanguage: translation.resolvedLyricsTranslationTargetLanguage,
                runsConnectionTest: runsConnectionTest,
                credentialStore: credentialStore
            )
        } catch {
            problem = Self.message(for: error)
            return
        }
        var newTranslation = translation
        newTranslation.aiLyricsTranslationEndpoint = save.storedEndpoint
        newTranslation.aiLyricsTranslationModel = save.storedModel
        newTranslation.aiLyricsTranslationPrompt = save.storedPrompt
        translation = newTranslation
        onSave(save)
        dismiss()
    }

    private static func message(for error: Error) -> String {
        switch error as? AILyricsTranslationSettingsProblem {
        case .apiKeyNotStored:
            return String(
                localized: "The API key could not be stored in the Keychain.",
                comment: "Error shown when a new AI translation API key cannot be saved."
            )
        case .apiKeyNotRemoved:
            return String(
                localized: "The saved key could not be removed from the Keychain.",
                comment: "Error shown when the stored AI translation API key cannot be deleted."
            )
        case .invalidSettings(.invalidEndpoint):
            return String(
                localized: "The endpoint is not a valid URL.",
                comment: "Error shown when the AI translation endpoint is malformed."
            )
        case .invalidSettings(.insecureEndpoint):
            return String(
                localized: "Use HTTPS, or a loopback address such as http://localhost.",
                comment: "Error shown when the AI translation endpoint is plaintext and not loopback."
            )
        case .invalidSettings(.missingModel):
            return String(
                localized: "Enter a model name.",
                comment: "Error shown when no AI translation model is given."
            )
        case .invalidSettings(.missingTargetLanguage), .invalidSettings(.invalidTargetLanguage):
            return String(
                localized: "Enter a language tag such as zh-Hans or ja.",
                comment: "Error shown when the AI translation target language is not a valid language tag."
            )
        case .invalidSettings(.configurationTooLarge):
            return String(
                localized: "One of these values is too long.",
                comment: "Error shown when an AI translation setting exceeds its size limit."
            )
        case .invalidSettings(.lyricsTooLarge), .invalidSettings(.invalidResponse), .unusableSettings, nil:
            return String(
                localized: "These settings could not be used.",
                comment: "Generic error for invalid AI translation settings."
            )
        }
    }
}
