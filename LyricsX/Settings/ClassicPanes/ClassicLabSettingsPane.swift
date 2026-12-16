import LyricsXSettings
import SwiftUI
import UIFoundationSettingsUI

/// The classic settings window's Lab pane, laid out as the old window's:
/// the experiments, translation and Apple Music.
///
/// Until it is built, it shows its title only.
struct ClassicLabSettingsPane: View {
    static var settingsPage: SettingsPage {
        SettingsPage(
            title,
            id: ClassicSettingsPaneIdentifier.lab.rawValue,
            plainSymbol: "flask"
        ) {
            ClassicLabSettingsPane()
        }
    }

    private static var title: String {
        String(localized: "Lab", comment: "Title of the settings page for experimental features.")
    }

    var body: some View {
        Text(verbatim: Self.title)
            .font(.title2)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity)
            .padding(40)
    }
}
