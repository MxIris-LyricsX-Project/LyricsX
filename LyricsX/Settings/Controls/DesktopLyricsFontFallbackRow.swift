import LyricsXSettings
import SwiftUI
import UIFoundationSettingsUI

/// The desktop lyrics' fallback font and a button that removes it; nothing
/// while there is none.
///
/// Changing the desktop lyrics' font makes the old one the fallback
/// (`DesktopLyricsFontFallbackPolicy`, tested in `LyricsXSettingsTests`). The
/// row names the font itself, so its text is part of the control.
struct DesktopLyricsFontFallbackRow: View {
    @Setting(\.desktopLyrics.desktopLyricsFontNameFallback)
    private var fallbackFontNames

    var body: some View {
        if let fallbackFontName = fallbackFontNames.first {
            LabeledContent {
                Button("Remove Font Fallback", systemImage: "xmark.circle.fill") {
                    fallbackFontNames.removeAll()
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .help("Remove Font Fallback")
            } label: {
                Text("Font Fallback: \(fallbackFontName)")
            }
        }
    }
}
