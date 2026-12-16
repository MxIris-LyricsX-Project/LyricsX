import KeyboardShortcuts
import LyricsXSettings
import SwiftUI
import UIFoundationSettingsUI

/// The Shortcuts page: a recorder for each global shortcut.
///
/// The actions and their labels are `SettingsShortcutActions.all`, which both
/// window styles lay out; each recorder refuses a combination another action
/// already holds (`ConflictCheckedShortcutRecorder`).
struct ShortcutSettingsPage: View {
    static var settingsPage: SettingsPage {
        SettingsPage(
            String(localized: "Shortcuts", comment: "Title of the settings page for the global keyboard shortcuts."),
            id: SettingsPageIdentifier.shortcuts.rawValue,
            plainSymbol: "keyboard"
        ) {
            ShortcutSettingsPage()
        }
    }

    var body: some View {
        SettingsForm {
            Section {
                ForEach(SettingsShortcutActions.all, id: \.name) { action in
                    ConflictCheckedShortcutRecorder(for: action.name) {
                        Text(action.label)
                    }
                }
            }
        }
    }
}
