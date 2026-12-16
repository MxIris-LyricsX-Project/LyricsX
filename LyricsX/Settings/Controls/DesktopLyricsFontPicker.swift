import LyricsXSettings
import SwiftUI
import UIFoundationSettingsUI

/// The desktop lyrics' font, as a `FontPickerButton` in the look its layout
/// asks for.
///
/// Changing the font makes the one the user leaves the fallback
/// (`DesktopLyricsFontFallbackPolicy`, tested in `LyricsXSettingsTests`), so
/// characters the new font lacks still draw as they did. Both window styles
/// show this control, so the rule is applied here only;
/// `DesktopLyricsFontFallbackRow` shows the fallback and removes it.
struct DesktopLyricsFontPicker: View {
    private let style: FontPickerButton.Style

    @Setting(\.desktopLyrics)
    private var desktopLyrics

    init(style: FontPickerButton.Style = .button) {
        self.style = style
    }

    var body: some View {
        FontPickerButton(
            style: style,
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
}
