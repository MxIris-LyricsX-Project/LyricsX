import AppKit
import Combine
import LyricsXFoundation
import LyricsXSettings
import SwiftUI
import UIFoundationSettingsUI

/// The Lab page: the features still being tried out — following the
/// system-wide now playing app, Japanese readings, Touch Bar lyrics, writing
/// lyrics into Music, and the Search Lyrics panel's layout.
///
/// It holds what the old Lab pane held once the menu bar, translation, Apple
/// Music, lyrics window and lyrics source settings moved to pages of their
/// own. The search panel's layout stays in `UserDefaults`, where `defaults
/// write` can set it too (`SearchLyricsPanelLayoutChoice`).
struct LabSettingsPage: View {
    static var settingsPage: SettingsPage {
        SettingsPage(
            String(localized: "Lab", comment: "Title of the settings page for experimental features."),
            id: SettingsPageIdentifier.lab.rawValue,
            symbol: "flask"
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

    @State
    private var searchLyricsPanelLayout = SearchLyricsPanelLayoutChoice()

    var body: some View {
        SettingsForm {
            Section {
                Text("Here are some experimental features that may not be stable enough, and may be removed in the future.")
                    .foregroundStyle(.secondary)
            }

            Section {
                Toggle("Use system wide now playing application", isOn: $lab.useSystemWideNowPlaying)
                Button("Customize allows applications", action: showNowPlayingApplications)
                    .disabled(!lab.useSystemWideNowPlaying)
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
                Picker("Search Lyrics layout:", selection: searchLyricsPanelLayoutSelection) {
                    Text("Side by Side")
                        .tag(LyricsSearchPanelLayout.split)
                    Text("Stacked")
                        .tag(LyricsSearchPanelLayout.stacked)
                }
            }
        }
    }

    private var searchLyricsPanelLayoutSelection: Binding<LyricsSearchPanelLayout> {
        Binding {
            searchLyricsPanelLayout.layout
        } set: { layout in
            searchLyricsPanelLayout.choose(layout)
        }
    }

    /// Presents the old AppKit list of allowed apps over the settings window.
    /// Step 10 of proposal 0006 replaces it with a SwiftUI sheet shown with
    /// `.sheet`, and this function with it.
    private func showNowPlayingApplications() {
        let viewController = NowPlayingApplicationListViewController()
        viewController.preferredContentSize = NSSize(width: 600, height: 500)
        LyricsXSettingsWindowController.presentLegacySheet(viewController)
    }
}

/// The Search Lyrics panel's layout as the Lab page edits it: read from, and
/// stored to, `UserDefaults` under `LyricsSearchPanelLayout`, where the panel
/// reads it.
///
/// It follows the key through key-value observing, so the menu shows a layout
/// set with `defaults write` while the page is open, as the old pane's did.
@MainActor
@Observable
final class SearchLyricsPanelLayoutChoice {
    private(set) var layout: LyricsSearchPanelLayout

    @ObservationIgnored
    private var layoutObservation: AnyCancellable?

    init() {
        layout = LyricsSearchPanelLayout.resolve(from: defaults)
        layoutObservation = defaults.publisher(for: .lyricsSearchPanelLayout)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.followStoredLayout()
                }
            }
    }

    /// Stores `layout`; the panel follows at once.
    func choose(_ layout: LyricsSearchPanelLayout) {
        layout.store(in: defaults)
        self.layout = layout
    }

    private func followStoredLayout() {
        let storedLayout = LyricsSearchPanelLayout.resolve(from: defaults)
        if storedLayout != layout {
            layout = storedLayout
        }
    }
}
