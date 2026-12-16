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

    // The old pane's grid, `cwU-lj-tR5` in the old window's storyboard at
    // 0de42b3b: its columns, rows and spacing, 20 pt from every edge of the
    // pane.

    /// The old window's columns: right-aligned labels, then the recorders.
    private static let labelColumnWidth: CGFloat = 300
    private static let recorderColumnWidth: CGFloat = 250
    private static let columnSpacing: CGFloat = 10

    /// The old window's recorders, at the leading end of their column.
    private static let recorderWidth: CGFloat = 160

    /// The old window's rows, 30 pt tall and 4 pt apart.
    private static let rowHeight: CGFloat = 30
    private static let rowSpacing: CGFloat = 4

    private static let margin: CGFloat = 20

    var body: some View {
        ClassicSettingsPaneScrollView {
            Grid(horizontalSpacing: Self.columnSpacing, verticalSpacing: Self.rowSpacing) {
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
            .padding(Self.margin)
            .frame(maxWidth: .infinity)
        }
    }
}
