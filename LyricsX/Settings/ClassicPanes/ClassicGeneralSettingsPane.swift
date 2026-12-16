import LyricsXSettings
import SwiftUI
import UIFoundationSettingsUI

/// The classic settings window's General pane, laid out as the old window's:
/// the preferred player, where lyrics are saved and read from, how they are
/// searched, the app's options and the settings window's style.
///
/// Until it is built, it shows its title and the settings window's style,
/// so the classic style can switch back to the sidebar.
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

    var body: some View {
        VStack(spacing: 20) {
            Text(verbatim: Self.title)
                .font(.title2)
                .foregroundStyle(.secondary)
            Grid(alignment: .leadingFirstTextBaseline) {
                GridRow {
                    Text("Settings window style:")
                        .gridColumnAlignment(.trailing)
                    SettingsWindowStylePicker {
                        Text("Settings window style:")
                    }
                    .labelsHidden()
                    .fixedSize()
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(20)
    }
}
