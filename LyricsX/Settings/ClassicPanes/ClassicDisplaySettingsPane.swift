import AppKit
import LyricsXSettings
import SwiftUI
import UIFoundationSettingsUI

/// The classic settings window's Display pane, laid out as the old window's:
/// the desktop lyrics on a Karaoke tab and the lyrics window on a Window tab.
///
/// Karaoke has the three layout switches and, labelled "Disable lyrics
/// when:", the three things that hide the lyrics; under a divider the font
/// field with its fallback, and the four colour wells side by side, each named
/// under it. Window has the lyrics window's font field and its two colours.
///
/// It holds the settings the sidebar style's Desktop Lyrics and Lyrics Window
/// pages hold for these, through the same bindings and shared controls:
/// changing the desktop lyrics' font goes through `DesktopLyricsFontPicker`,
/// which keeps the old font as the fallback, and each colour well takes
/// opacity exactly where the sidebar page's does.
struct ClassicDisplaySettingsPane: View {
    static var settingsPage: SettingsPage {
        SettingsPage(
            title,
            id: ClassicSettingsPaneIdentifier.display.rawValue,
            icon: .image(Image(nsImage: .latinTextFormatSymbol))
        ) {
            ClassicDisplaySettingsPane()
        }
    }

    private static var title: String {
        String(localized: "Display", comment: "Title of the classic settings window's pane for the desktop lyrics and the lyrics window.")
    }

    /// The old Karaoke tab's label column for the switches: "Disable lyrics
    /// when:" ended 223 pt into the tab, 14 pt before the checkboxes.
    private static let switchLabelColumnWidth: CGFloat = 203

    /// The old label column of the font fields and the lyrics window's
    /// colours, narrower than the switches': "Font:" ended 159 pt in.
    private static let fontLabelColumnWidth: CGFloat = 139

    /// The width each colour well and its name take in the row of four.
    private static let colorWellColumnWidth: CGFloat = 92

    @Setting(\.desktopLyrics)
    private var desktopLyrics

    @Setting(\.lyricsWindow)
    private var lyricsWindow

    var body: some View {
        ClassicSettingsPaneScrollView {
            TabView {
                karaokeTab
                    .tabItem { Text("Karaoke") }
                windowTab
                    .tabItem { Text("Window") }
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 14)
        }
    }

    // MARK: - Tabs

    /// The desktop lyrics.
    private var karaokeTab: some View {
        VStack(alignment: .leading, spacing: 16) {
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 14, verticalSpacing: 8) {
                GridRow {
                    emptyLabel
                    Toggle("Draggable", isOn: $desktopLyrics.desktopLyricsDraggable)
                }
                GridRow {
                    emptyLabel
                    Toggle("One line mode", isOn: $desktopLyrics.desktopLyricsOneLineMode)
                }
                GridRow {
                    emptyLabel
                    Toggle("Vertical mode", isOn: $desktopLyrics.desktopLyricsVerticalMode)
                }
                GridRow {
                    label(Text("Disable lyrics when:"), width: Self.switchLabelColumnWidth)
                    Toggle("Mouse passing by", isOn: $desktopLyrics.hideLyricsWhenMousePassingBy)
                }
                GridRow {
                    emptyLabel
                    Toggle("Music is not playing", isOn: $desktopLyrics.disableLyricsWhenPaused)
                }
                GridRow {
                    emptyLabel
                    Toggle("Taking a screenshot", isOn: $desktopLyrics.disableLyricsWhenSreenShot)
                }
            }

            Divider()

            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 14, verticalSpacing: 8) {
                GridRow {
                    label(Text("Font:"), width: Self.fontLabelColumnWidth)
                    DesktopLyricsFontPicker(style: .field(accessibilityLabel: String(localized: "Font:")))
                }
                GridRow {
                    emptyLabel
                    DesktopLyricsFontFallbackRow()
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            HStack(spacing: 0) {
                colorWell(Text("Background"), selection: $desktopLyrics.desktopLyricsBackgroundColor.color, supportsOpacity: true)
                colorWell(Text("Lyrics"), selection: $desktopLyrics.desktopLyricsColor.color, supportsOpacity: false)
                colorWell(Text("Progress"), selection: $desktopLyrics.desktopLyricsProgressColor.color, supportsOpacity: false)
                colorWell(Text("Shadow"), selection: $desktopLyrics.desktopLyricsShadowColor.color, supportsOpacity: true)
            }
            .frame(maxWidth: .infinity)
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// The lyrics window.
    private var windowTab: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 14, verticalSpacing: 12) {
            GridRow {
                label(Text("Font:"), width: Self.fontLabelColumnWidth)
                FontPickerButton(
                    style: .field(accessibilityLabel: String(localized: "Font:")),
                    fontName: $lyricsWindow.lyricsWindowFontName,
                    fontSize: $lyricsWindow.lyricsWindowFontSize
                )
            }
            GridRow {
                label(Text("Text:"), width: Self.fontLabelColumnWidth)
                ColorPicker("Text:", selection: $lyricsWindow.lyricsWindowTextColor.color, supportsOpacity: true)
                    .labelsHidden()
            }
            GridRow {
                label(Text("Highlight:"), width: Self.fontLabelColumnWidth)
                ColorPicker("Highlight:", selection: $lyricsWindow.lyricsWindowHighlightColor.color, supportsOpacity: true)
                    .labelsHidden()
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: - Cells

    /// A row's label, right-aligned in a label column `width` wide.
    private func label(_ text: Text, width: CGFloat) -> some View {
        text
            .frame(width: width, alignment: .trailing)
            .gridColumnAlignment(.trailing)
    }

    /// The label column of a row that has none: a checkbox or the font
    /// fallback sits in the control column.
    private var emptyLabel: some View {
        Color.clear
            .gridCellUnsizedAxes([.horizontal, .vertical])
    }

    /// A colour well with its name under it. The name labels the well for
    /// VoiceOver, so the text under it is left out of the accessibility tree.
    private func colorWell(_ title: Text, selection: Binding<Color>, supportsOpacity: Bool) -> some View {
        VStack(spacing: 6) {
            ColorPicker(selection: selection, supportsOpacity: supportsOpacity) {
                title
            }
            .labelsHidden()
            title
                .accessibilityHidden(true)
        }
        .frame(width: Self.colorWellColumnWidth)
    }
}
