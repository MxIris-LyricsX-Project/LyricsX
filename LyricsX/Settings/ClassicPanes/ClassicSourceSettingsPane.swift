import LyricsXSettings
import SwiftUI
import UIFoundationSettingsUI

/// The classic settings window's Source pane, laid out as the old window's:
/// the lyrics sources and how results are ranked.
///
/// Until it is built, it shows its title only.
struct ClassicSourceSettingsPane: View {
    static var settingsPage: SettingsPage {
        SettingsPage(
            title,
            id: ClassicSettingsPaneIdentifier.source.rawValue,
            plainSymbol: "list.bullet"
        ) {
            ClassicSourceSettingsPane()
        }
    }

    private static var title: String {
        String(localized: "Source", comment: "Title of the classic settings window's pane for the lyrics sources.")
    }

    var body: some View {
        Text(verbatim: Self.title)
            .font(.title2)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity)
            .padding(40)
    }
}
