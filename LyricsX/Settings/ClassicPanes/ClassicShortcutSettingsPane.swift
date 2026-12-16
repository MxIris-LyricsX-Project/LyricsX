import LyricsXSettings
import SwiftUI
import UIFoundationSettingsUI

/// The classic settings window's Shortcut pane, laid out as the old window's:
/// the ten global keyboard shortcuts.
///
/// Until it is built, it shows its title only.
struct ClassicShortcutSettingsPane: View {
    static var settingsPage: SettingsPage {
        SettingsPage(
            title,
            id: ClassicSettingsPaneIdentifier.shortcut.rawValue,
            plainSymbol: "keyboard"
        ) {
            ClassicShortcutSettingsPane()
        }
    }

    private static var title: String {
        String(localized: "Shortcut", comment: "Title of the classic settings window's pane for the global keyboard shortcuts.")
    }

    var body: some View {
        Text(verbatim: Self.title)
            .font(.title2)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity)
            .padding(40)
    }
}
