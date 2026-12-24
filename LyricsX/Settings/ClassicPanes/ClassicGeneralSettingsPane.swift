import AppKit
import LaunchAtLogin
import LyricsAppCore
import LyricsSettings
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

    // MARK: Layout
    //
    // The old pane's measurements, from the old window's storyboard at
    // 0de42b3b: the "Preferred music player" box (`FxG-RK-g7y`), the grid
    // under it (`hBJ-hq-S4u`) and the pane's constraints around both. The
    // controls keep SwiftUI's sizes; the space between them is the old pane's.

    /// The old window's columns: right-aligned labels, then the controls.
    private static let labelColumnWidth: CGFloat = 200
    private static let controlColumnWidth: CGFloat = 354

    /// From a label to its control: the label column's trailing padding of
    /// 11 pt and the grid's column spacing, NSGridView's default of 6 pt.
    private static let columnSpacing: CGFloat = 17

    /// Between rows: the grid sets no row spacing, so NSGridView's default.
    private static let rowSpacing: CGFloat = 6

    /// The grid's rows each had a fixed height: 30 pt for a row with a pop-up
    /// button or a field, and for some checkboxes; 20 pt for the others and
    /// for a divider; a caption's row as tall as the old pane laid it out.
    private static let tallRowHeight: CGFloat = 30
    private static let shortRowHeight: CGFloat = 20
    /// The old pane had no such row; as tall as its one-line caption's.
    private static let savingPathRowHeight: CGFloat = 20
    private static let ignoreSavedLyricsCaptionRowHeight: CGFloat = 48
    private static let strictSearchCaptionRowHeight: CGFloat = 20
    private static let stripBracketsCaptionRowHeight: CGFloat = 36

    /// The pane's margins: the box 24 pt below the top, the grid 20 pt from
    /// the sides and the bottom.
    private static let topMargin: CGFloat = 24
    private static let sideMargin: CGFloat = 20
    private static let bottomMargin: CGFloat = 20

    /// From the box's bottom edge to the grid.
    private static let playerBoxToGridSpacing: CGFloat = 10

    /// Inside the box: the icons 8 pt below its top, each radio button 9 pt
    /// below its icon, and 9 pt below the radio buttons to the box's bottom.
    private static let playerBoxTopInset: CGFloat = 8
    private static let playerIconToRadioButtonSpacing: CGFloat = 9
    private static let playerBoxBottomInset: CGFloat = 9

    /// The icons were 52 pt squares, 80 pt apart from centre to centre.
    private static let playerIconSide: CGFloat = 52
    private static let playerColumnWidth: CGFloat = 80

    /// The players in `MusicPlayerName(index:)` order, after Automatic.
    private static let playerIndices = Array(0 ... 4)

    @Setting(\.general)
    private var general

    var body: some View {
        let playerAdjustments = PreferredPlayerPolicy.adjustments(forPlayerIndex: general.preferredPlayerIndex)
        ClassicSettingsPaneScrollView {
            VStack(alignment: .leading, spacing: Self.playerBoxToGridSpacing) {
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
                    .padding(.top, Self.playerBoxTopInset)
                    .padding(.bottom, Self.playerBoxBottomInset)
                } label: {
                    Text("Preferred music player")
                }

                // Centred, not on the text baseline: the old grid placed each cell
                // in its row by the row's `yPlacement`, with `rowAlignment` none.
                Grid(alignment: .leading, horizontalSpacing: Self.columnSpacing, verticalSpacing: Self.rowSpacing) {
                    GridRow {
                        emptyLabel
                        Toggle("Auto launch & quit with music player", isOn: $general.launchAndQuitWithPlayer)
                            .disabled(playerAdjustments.disablesLaunchAndQuitWithPlayer)
                    }
                    .classicGridRowHeight(Self.tallRowHeight)
                    GridRow {
                        label(Text("Lyrics saving path:"))
                        LyricsSavingLocationPicker()
                    }
                    .classicGridRowHeight(Self.tallRowHeight)
                    // A row of its own, so the label above stays level with
                    // the menu.
                    GridRow {
                        emptyLabel
                        LyricsSavingPathText()
                            .frame(width: Self.controlColumnWidth, alignment: .leading)
                    }
                    .classicGridRowHeight(Self.savingPathRowHeight, yPlacement: .top)
                    GridRow {
                        emptyLabel
                        Toggle("Always ignore saved lyrics and search again", isOn: $general.ignoreCachedLyricsLibrary)
                    }
                    .classicGridRowHeight(Self.shortRowHeight)
                    GridRow {
                        emptyLabel
                        caption(Text("Skips only lyrics LyricsX saved itself, not embedded, beside-track or hand-picked ones. Used anyway when a search finds nothing."))
                    }
                    .classicGridRowHeight(Self.ignoreSavedLyricsCaptionRowHeight, yPlacement: .top)
                    GridRow {
                        emptyLabel
                        Toggle("Load lyrics from music file (order: embedded > beside)", isOn: $general.loadLyricsBesideTrack)
                            .disabled(playerAdjustments.disablesLyricsBesideTrack)
                    }
                    .classicGridRowHeight(Self.shortRowHeight, yPlacement: .top)
                    GridRow {
                        emptyLabel
                        Toggle("Allow writing changes back to lyrics beside the track", isOn: $general.writeBackToLyricsBesideTrack)
                            .disabled(playerAdjustments.disablesLyricsBesideTrack || !general.loadLyricsBesideTrack)
                    }
                    .classicGridRowHeight(Self.shortRowHeight, yPlacement: .top)
                    GridRow {
                        emptyLabel
                        Toggle("Allow writing offset changes back to lyrics embedded in Music", isOn: $general.writeBackOffsetsToEmbeddedLyrics)
                            .disabled(playerAdjustments.disablesLyricsBesideTrack || !general.loadLyricsBesideTrack)
                    }
                    .classicGridRowHeight(Self.shortRowHeight, yPlacement: .top)
                    GridRow {
                        label(Text("Language (Requires Restart):"))
                        InterfaceLanguagePicker {
                            Text("Language (Requires Restart):")
                        }
                        .labelsHidden()
                        .fixedSize()
                    }
                    .classicGridRowHeight(Self.tallRowHeight)
                    GridRow {
                        label(Text("Global offset (ms):"))
                        GlobalLyricsOffsetEditor()
                    }
                    .classicGridRowHeight(Self.tallRowHeight)

                    Divider()
                        .gridCellColumns(2)
                        .classicGridRowHeight(Self.shortRowHeight)

                    GridRow {
                        emptyLabel
                        Toggle("Strict Search", isOn: $general.strictSearchEnabled)
                    }
                    .classicGridRowHeight(Self.shortRowHeight)
                    GridRow {
                        emptyLabel
                        caption(Text("Search result match the exact search term"))
                    }
                    .classicGridRowHeight(Self.strictSearchCaptionRowHeight, yPlacement: .top)
                    GridRow {
                        emptyLabel
                        Toggle("Strip brackets from search title", isOn: $general.stripSearchTitleBracketsEnabled)
                    }
                    .classicGridRowHeight(Self.shortRowHeight)
                    GridRow {
                        emptyLabel
                        caption(Text("Strip brackets from the title before searching. Strict Search then matches the stripped title."))
                    }
                    .classicGridRowHeight(Self.stripBracketsCaptionRowHeight, yPlacement: .top)
                    GridRow {
                        emptyLabel
                        Toggle("Prefer bilingual lyrics", isOn: $general.preferBilingualLyrics)
                    }
                    .classicGridRowHeight(Self.tallRowHeight)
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
                    .classicGridRowHeight(Self.tallRowHeight)

                    Divider()
                        .gridCellColumns(2)
                        .classicGridRowHeight(Self.shortRowHeight)

                    GridRow {
                        emptyLabel
                        LaunchAtLogin.Toggle {
                            Text("Launch at login")
                        }
                    }
                    .classicGridRowHeight(Self.tallRowHeight)
                    GridRow {
                        emptyLabel
                        Toggle("Hide Menu Bar Items", isOn: $general.hideMenuBarItems)
                    }
                    .classicGridRowHeight(Self.tallRowHeight)
                    GridRow {
                        emptyLabel
                        Toggle("Receive beta updates", isOn: $general.receiveBetaUpdates)
                    }
                    .classicGridRowHeight(Self.tallRowHeight)
                    GridRow {
                        label(Text("Settings window style:"))
                        SettingsWindowStylePicker {
                            Text("Settings window style:")
                        }
                        .labelsHidden()
                        .fixedSize()
                    }
                    .classicGridRowHeight(Self.tallRowHeight)
                }
            }
            .padding(.top, Self.topMargin)
            .padding(.horizontal, Self.sideMargin)
            .padding(.bottom, Self.bottomMargin)
        }
    }

    // MARK: - Preferred player

    /// One player's column in the box: its icon, and its radio button under
    /// it. Clicking the icon chooses the player, as the old icon clicked its
    /// radio button; the radio button tells VoiceOver which player it is, so
    /// the icon stays out of the accessibility tree.
    private func playerColumn(title: String, icon: NSImage, playerIndex: Int) -> some View {
        VStack(spacing: Self.playerIconToRadioButtonSpacing) {
            Button {
                general.preferredPlayerChoice = playerIndex
            } label: {
                Image(nsImage: icon)
                    .resizable()
                    .scaledToFit()
                    .frame(width: Self.playerIconSide, height: Self.playerIconSide)
            }
            .buttonStyle(.plain)
            .accessibilityHidden(true)
            RadioButton(title, value: playerIndex, selection: $general.preferredPlayerChoice)
                .fixedSize()
        }
        .frame(width: Self.playerColumnWidth)
    }

    // MARK: - Grid cells

    /// A row's label, right-aligned in the label column.
    private func label(_ text: Text) -> some View {
        text
            .frame(width: Self.labelColumnWidth, alignment: .trailing)
            .gridColumnAlignment(.trailing)
    }

    /// The label column of a row that has none: a whole-row checkbox or a
    /// caption sits in the control column. Of no size, rather than a
    /// `Color` the grid must be told not to size by: the row's height
    /// modifier wraps every cell, and a wrapped `Color` would take what it is
    /// offered.
    private var emptyLabel: some View {
        Color.clear
            .frame(width: 0, height: 0)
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
