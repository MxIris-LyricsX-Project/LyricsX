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

    @State
    private var isShowingNowPlayingApplications = false

    var body: some View {
        SettingsForm {
            Section {
                Text("Here are some experimental features that may not be stable enough, and may be removed in the future.")
                    .foregroundStyle(.secondary)
            }

            Section {
                Toggle("Use system wide now playing application", isOn: $lab.useSystemWideNowPlaying)
                Button("Customize allows applications") {
                    isShowingNowPlayingApplications = true
                }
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
        .onAppear(perform: searchLyricsPanelLayout.start)
        .sheet(isPresented: $isShowingNowPlayingApplications) {
            NowPlayingApplicationsSheet()
        }
    }

    private var searchLyricsPanelLayoutSelection: Binding<LyricsSearchPanelLayout> {
        Binding {
            searchLyricsPanelLayout.layout
        } set: { layout in
            searchLyricsPanelLayout.choose(layout)
        }
    }
}

/// The Search Lyrics panel's layout as the Lab page edits it: read from, and
/// stored to, `UserDefaults` under `LyricsSearchPanelLayout`, where the panel
/// reads it.
///
/// From `start()` it follows the key through key-value observing, so the menu
/// shows a layout set with `defaults write` while the page is open, as the
/// old pane's did.
@MainActor
@Observable
final class SearchLyricsPanelLayoutChoice {
    /// The stored layout once `start()` has read it.
    private(set) var layout = LyricsSearchPanelLayout.default

    @ObservationIgnored
    private var layoutObservation: AnyCancellable?

    /// Reads the stored layout and follows the key, once.
    func start() {
        guard layoutObservation == nil else { return }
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
