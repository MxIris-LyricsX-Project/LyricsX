import LyricsXSettings
import SwiftUI
import UIFoundationSettingsUI

/// The Desktop Lyrics page: how the desktop lyrics are laid out, their font
/// and fallback font, their four colours, and when they hide.
///
/// It holds what the old Display pane's Karaoke tab held. Changing the font
/// makes the old one the fallback (`DesktopLyricsFontFallbackPolicy`), and the
/// colours go through `Binding<ArchivedColor>.color`, which reads and writes
/// them without loss; both are tested in `LyricsXSettingsTests`.
struct DesktopLyricsSettingsPage: View {
    static var settingsPage: SettingsPage {
        SettingsPage(
            String(localized: "Desktop Lyrics", comment: "Title of the settings page for the desktop lyrics."),
            id: SettingsPageIdentifier.desktopLyrics.rawValue,
            symbol: "text.word.spacing"
        ) {
            DesktopLyricsSettingsPage()
        }
    }

    @Setting(\.desktopLyrics)
    private var desktopLyrics

    var body: some View {
        SettingsForm {
            Section {
                Toggle("One line mode", isOn: $desktopLyrics.desktopLyricsOneLineMode)
                Toggle("Vertical mode", isOn: $desktopLyrics.desktopLyricsVerticalMode)
                Toggle("Draggable", isOn: $desktopLyrics.desktopLyricsDraggable)
            }

            Section {
                LabeledContent("Font:") {
                    FontPickerButton(
                        fontName: $desktopLyrics.desktopLyricsFontName,
                        fontSize: $desktopLyrics.desktopLyricsFontSize
                    ) { oldFont, newFont in
                        desktopLyrics.desktopLyricsFontNameFallback = DesktopLyricsFontFallbackPolicy.fallbackFontNames(
                            desktopLyrics.desktopLyricsFontNameFallback,
                            afterChangingFrom: oldFont,
                            to: newFont
                        )
                    }
                }
                if let fallbackFontName = desktopLyrics.desktopLyricsFontNameFallback.first {
                    LabeledContent {
                        Button("Remove Font Fallback", systemImage: "xmark.circle.fill") {
                            desktopLyrics.desktopLyricsFontNameFallback.removeAll()
                        }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .help("Remove Font Fallback")
                    } label: {
                        Text("Font Fallback: \(fallbackFontName)")
                    }
                }
            }

            Section {
                ColorPicker("Lyrics", selection: $desktopLyrics.desktopLyricsColor.color, supportsOpacity: false)
                ColorPicker("Progress", selection: $desktopLyrics.desktopLyricsProgressColor.color, supportsOpacity: false)
                ColorPicker("Shadow", selection: $desktopLyrics.desktopLyricsShadowColor.color, supportsOpacity: true)
                ColorPicker("Background", selection: $desktopLyrics.desktopLyricsBackgroundColor.color, supportsOpacity: true)
            }

            Section {
                LabeledContent("Disable lyrics when:") {
                    VStack(alignment: .leading) {
                        Toggle("Music is not playing", isOn: $desktopLyrics.disableLyricsWhenPaused)
                        Toggle("Taking a screenshot", isOn: $desktopLyrics.disableLyricsWhenSreenShot)
                        Toggle("Mouse passing by", isOn: $desktopLyrics.hideLyricsWhenMousePassingBy)
                    }
                    .toggleStyle(.checkbox)
                }
            }
        }
    }
}
