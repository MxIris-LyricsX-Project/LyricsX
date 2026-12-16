import AppKit
import LyricsXSettings
import SwiftUI
import UIFoundationSettingsUI

/// The classic settings window's Display pane, laid out as the old window's:
/// the desktop lyrics and the lyrics window, on two tabs.
///
/// Until it is built, it shows its title only.
struct ClassicDisplaySettingsPane: View {
    static var settingsPage: SettingsPage {
        SettingsPage(
            title,
            id: ClassicSettingsPaneIdentifier.display.rawValue,
            icon: .image(Image(nsImage: latinTextFormatSymbol))
        ) {
            ClassicDisplaySettingsPane()
        }
    }

    private static var title: String {
        String(localized: "Display", comment: "Title of the classic settings window's pane for the desktop lyrics and the lyrics window.")
    }

    /// `textformat` with its script variant pinned to Latin. From macOS 15
    /// the system draws the symbol as 格式 in a Chinese interface, which only
    /// repeats the tab's label beneath it; the old window pinned it too.
    private static var latinTextFormatSymbol: NSImage {
        let symbol = NSImage(systemSymbolName: "textformat", accessibilityDescription: nil) ?? NSImage()
        return symbol.withLocale(Locale(identifier: "en"))
    }

    var body: some View {
        Text(verbatim: Self.title)
            .font(.title2)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity)
            .padding(40)
    }
}
