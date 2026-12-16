import AppKit
import LyricsXSettings
import SwiftUI
import UIFoundationSettingsUI

/// The Lab page: the features still being tried out — following the
/// system-wide now playing app, Japanese readings, Touch Bar lyrics, writing
/// lyrics into Music, and the Search Lyrics panel's layout.
///
/// It holds what the old Lab pane held once the menu bar, translation, Apple
/// Music, lyrics window and lyrics source settings moved to pages of their
/// own. The allowed apps' sheet and the search panel's layout are shared
/// controls (`NowPlayingApplicationsButton`, `SearchLyricsPanelLayoutPicker`).
struct LabSettingsPage: View {
    static var settingsPage: SettingsPage {
        SettingsPage(
            String(localized: "Lab", comment: "Title of the settings page for experimental features."),
            id: SettingsPageIdentifier.lab.rawValue,
            plainSymbol: "flask"
        ) {
            LabSettingsPage()
        }
    }

    @Setting(\.lab)
    private var lab

    @Setting(\.desktopLyrics)
    private var desktopLyrics

    @Setting(\.menuBar.touchBarLyricsEnabled)
    private var touchBarLyricsEnabled

    var body: some View {
        SettingsForm {
            Section {
                Text("Here are some experimental features that may not be stable enough, and may be removed in the future.")
                    .foregroundStyle(.secondary)
            }

            Section {
                Toggle("Use system wide now playing application", isOn: $lab.useSystemWideNowPlaying)
                NowPlayingApplicationsButton()
            }

            Section {
                Toggle("Automatically generate furigana for Japanese lyrics", isOn: $desktopLyrics.desktopLyricsEnableFurigana)
                Toggle("Use source-provided kana when available", isOn: $desktopLyrics.desktopLyricsUseSourceKana)
                    .disabled(!desktopLyrics.desktopLyricsEnableFurigana)
                Toggle("Automatically generate romaji for Japanese lyrics", isOn: $desktopLyrics.desktopLyricsEnableRomajin)
            }

            Section {
                Toggle("Enable Touch Bar lyrics", isOn: $touchBarLyricsEnabled)
                Button("Customize TouchBar") {
                    NSApplication.shared.toggleTouchBarCustomizationPalette(nil)
                }
                .disabled(!touchBarLyricsEnabled)
            }

            Section {
                LabeledContent("Write lyrics to iTunes:") {
                    VStack(alignment: .leading) {
                        Toggle("Automatically", isOn: $lab.writeToiTunesAutomatically)
                        Toggle("With translation", isOn: $lab.writeiTunesWithTranslation)
                        Toggle("Convert to plain LRC (no karaoke)", isOn: $lab.writeiTunesConvertToPlainLRC)
                    }
                    .toggleStyle(.checkbox)
                }
            }

            Section {
                SearchLyricsPanelLayoutPicker {
                    Text("Search Lyrics layout:")
                }
            }
        }
    }
}
