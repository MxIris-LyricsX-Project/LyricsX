import AppKit
import LyricsXSettings
import SwiftUI
import UIFoundationSettingsUI

/// The Menu Bar page: the status item's icon and playback controls, when its
/// lyric line hides, and the line's karaoke progress with its colour.
///
/// It holds the menu bar switches the old Lab pane had. The karaoke progress
/// needs macOS 26; below it the row is off-limits and says so. Which of the
/// row's controls can be used, and what "Use Accent Color" does, are
/// `MenuBarKaraokeProgressPolicy`'s; the colour picker goes through
/// `Binding<ArchivedColor?>.color(fallback:)`, which shows the accent colour
/// while none is picked. Both are tested in `LyricsXSettingsTests`.
struct MenuBarSettingsPage: View {
    static var settingsPage: SettingsPage {
        SettingsPage(
            String(localized: "Menu Bar", comment: "Title of the settings page for the menu bar's status item and lyrics."),
            id: SettingsPageIdentifier.menuBar.rawValue,
            symbol: "menubar.rectangle"
        ) {
            MenuBarSettingsPage()
        }
    }

    @Setting(\.menuBar)
    private var menuBar

    var body: some View {
        let karaokeProgressControlStates = MenuBarKaraokeProgressPolicy.controlStates(
            for: menuBar,
            isAvailable: MenuBarKaraokeProgressPolicy.isAvailableOnThisSystem
        )
        SettingsForm {
            Section {
                Toggle("Combine menubar icon with menubar lyrics", isOn: $menuBar.combinedMenubarLyrics)
                Toggle("Show playback controls in menu bar", isOn: $menuBar.menuBarPlaybackControlsEnabled)
                Toggle("Hide menu bar lyrics when paused", isOn: $menuBar.menuBarHidesLyricsWhenPaused)
            }

            Section {
                Toggle(isOn: $menuBar.menuBarKaraokeProgressEnabled) {
                    Text("Show karaoke progress in menu bar lyrics")
                    if !MenuBarKaraokeProgressPolicy.isAvailableOnThisSystem {
                        Text("Requires macOS 26 or later")
                    }
                }
                .disabled(!karaokeProgressControlStates.isProgressToggleEnabled)
                LabeledContent("Karaoke progress color") {
                    HStack {
                        ColorPicker(
                            "Karaoke progress color",
                            selection: $menuBar.menuBarKaraokeProgressColor.color(fallback: .controlAccentColor),
                            supportsOpacity: false
                        )
                        .labelsHidden()
                        Button("Use Accent Color", action: useAccentColor)
                            .disabled(!karaokeProgressControlStates.isUseAccentColorEnabled)
                    }
                }
                .disabled(!karaokeProgressControlStates.isColorPickerEnabled)
            }
        }
    }

    private func useAccentColor() {
        var editedMenuBar = menuBar
        MenuBarKaraokeProgressPolicy.useAccentColor(in: &editedMenuBar)
        menuBar = editedMenuBar
    }
}
