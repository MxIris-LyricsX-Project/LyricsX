import LyricsXSettings
import SwiftUI
import UIFoundationSettingsUI

/// The Lyrics Window page: the lyrics window's font and colours, and the
/// Apple Music-style window with its higher-resolution cover.
///
/// It holds what the old Display pane's Window tab held, and the two Apple
/// Music-style window switches the Lab pane had. The Apple Music-style window
/// needs macOS 15; below it the switch is off-limits and says so.
struct LyricsWindowSettingsPage: View {
    static var settingsPage: SettingsPage {
        SettingsPage(
            String(localized: "Lyrics Window", comment: "Title of the settings page for the lyrics window."),
            id: SettingsPageIdentifier.lyricsWindow.rawValue,
            plainSymbol: "macwindow"
        ) {
            LyricsWindowSettingsPage()
        }
    }

    @Setting(\.lyricsWindow)
    private var lyricsWindow

    @Setting(\.lyricsSources.highResolutionPanelArtworkEnabled)
    private var highResolutionPanelArtworkEnabled

    /// The Apple Music-style window is built on macOS 15 API.
    private static let appleMusicLyricsWindowSwitch = AppleMusicLyricsWindowSwitchPolicy.switchState(
        isAvailable: AppleMusicLyricsWindowSwitchPolicy.isAvailableOnThisSystem
    )

    var body: some View {
        SettingsForm {
            Section {
                LabeledContent("Font:") {
                    FontPickerButton(
                        fontName: $lyricsWindow.lyricsWindowFontName,
                        fontSize: $lyricsWindow.lyricsWindowFontSize
                    )
                }
                ColorPicker("Text:", selection: $lyricsWindow.lyricsWindowTextColor.color, supportsOpacity: true)
                ColorPicker("Highlight:", selection: $lyricsWindow.lyricsWindowHighlightColor.color, supportsOpacity: true)
            }

            Section {
                Toggle(isOn: $lyricsWindow.useAppleMusicLyricsWindow) {
                    Text("Use Apple Music-style lyrics window")
                    if Self.appleMusicLyricsWindowSwitch.showsSystemRequirement {
                        Text("Requires macOS 15 or later")
                    }
                }
                .disabled(!Self.appleMusicLyricsWindowSwitch.isToggleEnabled)
                Toggle(
                    "Use a higher-resolution cover in the Apple Music-style window",
                    isOn: $highResolutionPanelArtworkEnabled
                )
            }
        }
    }
}
