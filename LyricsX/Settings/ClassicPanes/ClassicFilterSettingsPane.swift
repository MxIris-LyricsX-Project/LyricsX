import LyricsXSettings
import SwiftUI
import UIFoundationSettingsUI

/// The classic settings window's Filter pane, laid out as the old window's:
/// the lyrics filter's switch and keywords.
///
/// Until it is built, it shows its title only.
struct ClassicFilterSettingsPane: View {
    static var settingsPage: SettingsPage {
        SettingsPage(
            title,
            id: ClassicSettingsPaneIdentifier.filter.rawValue,
            plainSymbol: "line.3.horizontal.decrease"
        ) {
            ClassicFilterSettingsPane()
        }
    }

    private static var title: String {
        String(localized: "Filter", comment: "Title of the settings page for the lyrics filter.")
    }

    var body: some View {
        Text(verbatim: Self.title)
            .font(.title2)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity)
            .padding(40)
    }
}
