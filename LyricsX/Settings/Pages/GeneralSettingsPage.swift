import AppKit
import LaunchAtLogin
import LyricsXSettings
import MusicPlayer
import SwiftUI
import UIFoundationSettingsUI

/// The General page: the preferred player, where lyrics are saved and read
/// from, how they are searched and shown, the global offset, the app's
/// language, login and update options, and the settings window's style.
///
/// It holds what the old General pane held. Choosing a player clears what it
/// turns off (`preferredPlayerChoice`, through `PreferredPlayerPolicy`,
/// tested in `LyricsXSettings`). The saving location, the global offset and
/// the language menu are shared controls (`LyricsSavingLocationPicker`,
/// `GlobalLyricsOffsetEditor`, `InterfaceLanguagePicker`), which bring their
/// rules, storing and panels with them. The helper login item follows the
/// launch-and-quit setting through `AppDelegate`'s subscription, not through
/// this page.
struct GeneralSettingsPage: View {
    static var settingsPage: SettingsPage {
        SettingsPage(
            String(localized: "General", comment: "Title of the settings page for general settings."),
            id: SettingsPageIdentifier.general.rawValue,
            symbol: "gearshape"
        ) {
            GeneralSettingsPage()
        }
    }

    @Setting(\.general)
    private var general

    var body: some View {
        let playerAdjustments = PreferredPlayerPolicy.adjustments(forPlayerIndex: general.preferredPlayerIndex)
        SettingsForm {
            Section("Preferred music player") {
                Picker(selection: $general.preferredPlayerChoice) {
                    playerLabel(Text("Auto"), icon: #imageLiteral(resourceName: "now_playing_icon"))
                        .tag(PreferredPlayerPolicy.automaticPlayerIndex)
                    ForEach(Self.playerIndices, id: \.self) { playerIndex in
                        if let player = MusicPlayerName(index: playerIndex) {
                            playerLabel(Text(verbatim: Self.title(of: player)), icon: player.icon)
                                .tag(playerIndex)
                        }
                    }
                } label: {
                    EmptyView()
                }
                .pickerStyle(.radioGroup)
                .labelsHidden()
                Toggle("Auto launch & quit with music player", isOn: $general.launchAndQuitWithPlayer)
                    .disabled(playerAdjustments.disablesLaunchAndQuitWithPlayer)
            }

            Section("Lyrics Files") {
                LabeledContent("Lyrics saving path:") {
                    LyricsSavingLocationPicker()
                }
                Toggle(isOn: $general.ignoreCachedLyricsLibrary) {
                    Text("Always ignore saved lyrics and search again")
                    Text("Skips only lyrics LyricsX saved itself, not embedded, beside-track or hand-picked ones. Used anyway when a search finds nothing.")
                }
                Toggle("Load lyrics from music file (order: embedded > beside)", isOn: $general.loadLyricsBesideTrack)
                    .disabled(playerAdjustments.disablesLyricsBesideTrack)
                Toggle("Allow writing changes back to lyrics beside the track", isOn: $general.writeBackToLyricsBesideTrack)
                    .disabled(playerAdjustments.disablesLyricsBesideTrack || !general.loadLyricsBesideTrack)
            }

            Section("Search & Display") {
                Toggle(isOn: $general.strictSearchEnabled) {
                    Text("Strict Search")
                    Text("Search result match the exact search term")
                }
                Toggle(isOn: $general.stripSearchTitleBracketsEnabled) {
                    Text("Strip brackets from search title")
                    Text("Strip brackets from the title before searching. Strict Search then matches the stripped title.")
                }
                Toggle("Prefer bilingual lyrics", isOn: $general.preferBilingualLyrics)
                Picker("Auto Chinese conversion:", selection: $general.chineseConversionIndex) {
                    Text("No Conversion").tag(0)
                    Text("Simplified Chinese").tag(1)
                    Text("Traditional Chinese").tag(2)
                    Text("Traditional Chinese(Taiwan)").tag(3)
                    Text("Traditional Chinese(Hong Kong)").tag(4)
                }
                LabeledContent("Global offset (ms):") {
                    GlobalLyricsOffsetEditor()
                }
            }

            Section("App") {
                InterfaceLanguagePicker {
                    Text("Language (Requires Restart):")
                }
                LaunchAtLogin.Toggle {
                    Text("Launch at login")
                }
                Toggle("Hide Menu Bar Items", isOn: $general.hideMenuBarItems)
                Toggle("Receive beta updates", isOn: $general.receiveBetaUpdates)
                SettingsWindowStylePicker {
                    Text("Settings window style:")
                }
            }
        }
    }

    // MARK: - Preferred player

    /// The players in `MusicPlayerName(index:)` order, after Automatic.
    private static let playerIndices = Array(0 ... 4)

    /// The names the old pane showed: Music is still "iTunes" there, and
    /// none of them is translated.
    private static func title(of player: MusicPlayerName) -> String {
        switch player {
        case .appleMusic: "iTunes"
        case .spotify: "Spotify"
        case .vox: "Vox"
        case .audirvana: "Audirvana"
        case .swinsian: "Swinsian"
        }
    }

    private func playerLabel(_ title: Text, icon: NSImage) -> some View {
        Label {
            title
        } icon: {
            Image(nsImage: icon)
                .resizable()
                .scaledToFit()
                .frame(width: 18, height: 18)
        }
    }
}
