import FoundationToolbox
import LyricsXFoundation
import LyricsXSettings
import SwiftUI
import UIFoundationSettingsUI

/// The Translation page: which translation the lyrics show, what translates
/// the lines that have none, into which language, and how that went.
///
/// It holds what the old Lab pane's lyrics translation box held, as the
/// shared `TranslationSettingsControls`. The page keeps their
/// `TranslationSettingsPageModel`: it starts it when it appears, and stops its
/// AI connection test when it goes away or the window closes.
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
            plainSymbol: "translate"
        ) {
            TranslationSettingsPage()
        }
    }

    @State
    private var model = TranslationSettingsPageModel()

    var body: some View {
        SettingsForm {
            Section {
                TranslationSettingsControls.DisplayLanguageField(model: model) {
                    Text("Display language:")
                }
            }

            Section {
                LabeledContent("Translation:") {
                    TranslationSettingsControls.EnginePicker(model: model)
                }
                TranslationSettingsControls.TargetLanguageField(model: model) {
                    Text("Target language:")
                }
                TranslationSettingsControls.StatusRow(model: model)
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
        .onAppear(perform: model.start)
        // The page stays in the window while it is closed, so closing the
        // window does what leaving the page does; the old pane cancelled the
        // connection test then too.
        .onDisappear {
            model.stopConnectionTest()
        }
        .onSettingsWindowClose {
            model.stopConnectionTest()
        }
    }
}
