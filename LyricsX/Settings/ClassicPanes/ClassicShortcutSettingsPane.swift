import LyricsXSettings
import SwiftUI
import UIFoundationSettingsUI

/// The classic settings window's Shortcut pane, laid out as the old window's:
/// one grid of the ten global keyboard shortcuts, each a right-aligned label
/// beside its recorder.
///
/// The actions, their order and their labels are `SettingsShortcutActions.all`,
/// the table the sidebar style's Shortcuts page lays out too, so the last
/// label names the settings window as the sidebar page does. Each recorder
/// refuses a combination another action already holds
/// (`ConflictCheckedShortcutRecorder`).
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

    /// The old window's columns: right-aligned labels, then the recorders.
    private static let labelColumnWidth: CGFloat = 300
    private static let recorderColumnWidth: CGFloat = 250

    /// The old window's recorders, at the leading end of their column.
    private static let recorderWidth: CGFloat = 160

    /// The old window's rows.
    private static let rowHeight: CGFloat = 30

    var body: some View {
        ClassicSettingsPaneScrollView {
            Grid(horizontalSpacing: 10, verticalSpacing: 4) {
                ForEach(SettingsShortcutActions.all, id: \.name) { action in
                    GridRow {
                        Text(action.label)
                            .frame(width: Self.labelColumnWidth, alignment: .trailing)
                            .gridColumnAlignment(.trailing)
                        ConflictCheckedShortcutRecorder(for: action.name) {
                            Text(action.label)
                        }
                        .labelsHidden()
                        .frame(width: Self.recorderWidth)
                        .frame(width: Self.recorderColumnWidth, height: Self.rowHeight, alignment: .leading)
                    }
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity)
        }
    }
}
