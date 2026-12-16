import AppKit
import LaunchAtLogin
import LyricsXSettings
import MusicPlayer
import SwiftUI
import UIFoundationSettingsUI

/// The classic settings window's General pane, laid out as the old window's:
/// the preferred player in a box, then a grid of labels and controls — where
/// lyrics are saved and read from, the app's language and the global offset;
/// how lyrics are searched; the app's options and the settings window's
/// style.
///
/// It holds the settings the sidebar style's General page holds, through
/// the same bindings and shared controls, so both styles keep one set of
/// rules: choosing a player goes through `preferredPlayerChoice`
/// (`PreferredPlayerPolicy`), and the saving location, the language menu
/// and the global offset bring their storing and panels with them.
struct ClassicGeneralSettingsPane: View {
    static var settingsPage: SettingsPage {
        SettingsPage(
            title,
            id: ClassicSettingsPaneIdentifier.general.rawValue,
            plainSymbol: "gearshape"
        ) {
            ClassicGeneralSettingsPane()
        }
    }

    private static var title: String {
        String(localized: "General", comment: "Title of the settings page for general settings.")
    }

    /// The old window's columns: right-aligned labels, then the controls.
    private static let labelColumnWidth: CGFloat = 200
    private static let controlColumnWidth: CGFloat = 354

    /// The players in `MusicPlayerName(index:)` order, after Automatic.
    private static let playerIndices = Array(0 ... 4)

    @Setting(\.general)
    private var general

    var body: some View {
        let playerAdjustments = PreferredPlayerPolicy.adjustments(forPlayerIndex: general.preferredPlayerIndex)
        ClassicSettingsPaneScrollView {
            VStack(alignment: .leading, spacing: 16) {
                GroupBox {
                    HStack(spacing: 0) {
                        playerColumn(
                            title: String(localized: "Auto"),
                            icon: #imageLiteral(resourceName: "now_playing_icon"),
                            playerIndex: PreferredPlayerPolicy.automaticPlayerIndex
                        )
                        ForEach(Self.playerIndices, id: \.self) { playerIndex in
                            if let player = MusicPlayerName(index: playerIndex) {
                                playerColumn(title: player.preferredPlayerTitle, icon: player.icon, playerIndex: playerIndex)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                } label: {
                    Text("Preferred music player")
                }

                Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 11, verticalSpacing: 8) {
                    GridRow {
                        emptyLabel
                        Toggle("Auto launch & quit with music player", isOn: $general.launchAndQuitWithPlayer)
                            .disabled(playerAdjustments.disablesLaunchAndQuitWithPlayer)
                    }
                    GridRow {
                        label(Text("Lyrics saving path:"))
                        LyricsSavingLocationPicker()
                    }
                    GridRow {
                        emptyLabel
                        Toggle("Always ignore saved lyrics and search again", isOn: $general.ignoreCachedLyricsLibrary)
                    }
                    GridRow {
                        emptyLabel
                        caption(Text("Skips only lyrics LyricsX saved itself, not embedded, beside-track or hand-picked ones. Used anyway when a search finds nothing."))
                    }
                    GridRow {
                        emptyLabel
                        Toggle("Load lyrics from music file (order: embedded > beside)", isOn: $general.loadLyricsBesideTrack)
                            .disabled(playerAdjustments.disablesLyricsBesideTrack)
                    }
                    GridRow {
                        emptyLabel
                        Toggle("Allow writing changes back to lyrics beside the track", isOn: $general.writeBackToLyricsBesideTrack)
                            .disabled(playerAdjustments.disablesLyricsBesideTrack || !general.loadLyricsBesideTrack)
                    }
                    GridRow {
                        label(Text("Language (Requires Restart):"))
                        InterfaceLanguagePicker {
                            Text("Language (Requires Restart):")
                        }
                        .labelsHidden()
                        .fixedSize()
                    }
                    GridRow {
                        label(Text("Global offset (ms):"))
                        GlobalLyricsOffsetEditor()
                    }

                    Divider()
                        .gridCellColumns(2)

                    GridRow {
                        emptyLabel
                        Toggle("Strict Search", isOn: $general.strictSearchEnabled)
                    }
                    GridRow {
                        emptyLabel
                        caption(Text("Search result match the exact search term"))
                    }
                    GridRow {
                        emptyLabel
                        Toggle("Strip brackets from search title", isOn: $general.stripSearchTitleBracketsEnabled)
                    }
                    GridRow {
                        emptyLabel
                        caption(Text("Strip brackets from the title before searching. Strict Search then matches the stripped title."))
                    }
                    GridRow {
                        emptyLabel
                        Toggle("Prefer bilingual lyrics", isOn: $general.preferBilingualLyrics)
                    }
                    GridRow {
                        label(Text("Auto Chinese conversion:"))
                        Picker("Auto Chinese conversion:", selection: $general.chineseConversionIndex) {
                            Text("No Conversion").tag(0)
                            Text("Simplified Chinese").tag(1)
                            Text("Traditional Chinese").tag(2)
                            Text("Traditional Chinese(Taiwan)").tag(3)
                            Text("Traditional Chinese(Hong Kong)").tag(4)
                        }
                        .labelsHidden()
                        .fixedSize()
                    }

                    Divider()
                        .gridCellColumns(2)

                    GridRow {
                        emptyLabel
                        LaunchAtLogin.Toggle {
                            Text("Launch at login")
                        }
                    }
                    GridRow {
                        emptyLabel
                        Toggle("Hide Menu Bar Items", isOn: $general.hideMenuBarItems)
                    }
                    GridRow {
                        emptyLabel
                        Toggle("Receive beta updates", isOn: $general.receiveBetaUpdates)
                    }
                    GridRow {
                        label(Text("Settings window style:"))
                        SettingsWindowStylePicker {
                            Text("Settings window style:")
                        }
                        .labelsHidden()
                        .fixedSize()
                    }
                }
            }
            .padding(20)
        }
    }

    // MARK: - Preferred player

    /// One player's column in the box: its icon, and its radio button under
    /// it. Clicking the icon chooses the player, as the old icon clicked its
    /// radio button; the radio button tells VoiceOver which player it is, so
    /// the icon stays out of the accessibility tree.
    private func playerColumn(title: String, icon: NSImage, playerIndex: Int) -> some View {
        VStack(spacing: 8) {
            Button {
                general.preferredPlayerChoice = playerIndex
            } label: {
                Image(nsImage: icon)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 52, height: 52)
            }
            .buttonStyle(.plain)
            .accessibilityHidden(true)
            RadioButton(title, value: playerIndex, selection: $general.preferredPlayerChoice)
                .fixedSize()
        }
        .frame(width: 80)
    }

    // MARK: - Grid cells

    /// A row's label, right-aligned in the label column.
    private func label(_ text: Text) -> some View {
        text
            .frame(width: Self.labelColumnWidth, alignment: .trailing)
            .gridColumnAlignment(.trailing)
    }

    /// The label column of a row that has none: a whole-row checkbox or a
    /// caption sits in the control column.
    private var emptyLabel: some View {
        Color.clear
            .gridCellUnsizedAxes([.horizontal, .vertical])
    }

    /// A note under the checkbox it explains, lined up with it.
    private func caption(_ text: Text) -> some View {
        text
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: Self.controlColumnWidth, alignment: .leading)
    }
}
