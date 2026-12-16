import LyricsXSettings
import SwiftUI
import UIFoundationSettingsUI

/// The Menu Bar page: the status item's icon and playback controls, when its
/// lyric line hides, and the line's karaoke progress with its colour.
///
/// It holds the menu bar switches the old Lab pane had. The karaoke progress
/// needs macOS 26; below it the switch is off-limits and says so. Whether the
/// switch can be used is `MenuBarKaraokeProgressPolicy`'s, tested in
/// `LyricsXSettingsTests`; the colour row is a shared control
/// (`MenuBarKaraokeColorRow`) that follows the same policy.
struct MenuBarSettingsPage: View {
    static var settingsPage: SettingsPage {
        SettingsPage(
            String(localized: "Menu Bar", comment: "Title of the settings page for the menu bar's status item and lyrics."),
            id: SettingsPageIdentifier.menuBar.rawValue,
            plainSymbol: "menubar.rectangle"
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
                MenuBarKaraokeColorRow {
                    Text("Karaoke progress color")
                }
            }
        }
    }
}
