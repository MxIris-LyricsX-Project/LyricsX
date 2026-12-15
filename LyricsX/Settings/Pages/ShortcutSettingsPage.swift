import KeyboardShortcuts
import LyricsXSettings
import SwiftUI
import UIFoundationSettingsUI

/// The Shortcuts page: a recorder for each global shortcut.
///
/// The recorders read and write KeyboardShortcuts' own storage under the
/// names in `KeyboardShortcutNames.swift`, as the old pane's did, so the
/// shortcuts the user recorded stay where they were. A recording another
/// action already holds is refused, naming that action: one combination held
/// by two actions fired both. Which action is named is
/// `ShortcutConflictPolicy`'s, tested in `LyricsXSettingsTests`.
struct ShortcutSettingsPage: View {
    static var settingsPage: SettingsPage {
        SettingsPage(
            String(localized: "Shortcuts", comment: "Title of the settings page for the global keyboard shortcuts."),
            id: SettingsPageIdentifier.shortcuts.rawValue,
            symbol: "keyboard"
        ) {
            ShortcutSettingsPage()
        }
    }

    /// The page's actions in its order, each with the label beside its
    /// recorder.
    private static var actions: [(name: KeyboardShortcuts.Name, label: String)] {
        [
            (.toggleMenuBarLyrics, String(localized: "Show / Hide menu bar lyrics:", comment: "Shortcuts settings page: label of a shortcut recorder.")),
            (.toggleKaraokeLyrics, String(localized: "Show / Hide karaoke lyrics:", comment: "Shortcuts settings page: label of a shortcut recorder.")),
            (.showLyricsWindow, String(localized: "Show lyrics window:", comment: "Shortcuts settings page: label of a shortcut recorder.")),
            (.increaseOffset, String(localized: "Increase lyrics offset:", comment: "Shortcuts settings page: label of a shortcut recorder.")),
            (.decreaseOffset, String(localized: "Decrease lyrics offset:", comment: "Shortcuts settings page: label of a shortcut recorder.")),
            (.writeToiTunes, String(localized: "Write lyrics to iTunes:", comment: "Shortcuts settings page: label of a shortcut recorder.")),
            (.searchLyrics, String(localized: "Search lyrics:", comment: "Shortcuts settings page: label of a shortcut recorder.")),
            (.nextLyricsCandidate, String(localized: "Switch to next lyrics candidate:", comment: "Shortcuts settings page: label of a shortcut recorder.")),
            (.wrongLyrics, String(localized: "Mark as wrong lyrics:", comment: "Shortcuts settings page: label of a shortcut recorder.")),
            (.togglePreferences, String(localized: "Show / Hide preferences window:", comment: "Shortcuts settings page: label of a shortcut recorder.")),
        ]
    }

    var body: some View {
        let actions = Self.actions
        SettingsForm {
            Section {
                ForEach(actions, id: \.name) { action in
                    KeyboardShortcuts.Recorder(for: action.name) {
                        Text(action.label)
                    }
                    .shortcutValidation { shortcut in
                        Self.validate(shortcut, recordingName: action.name, among: actions)
                    }
                }
            }
        }
    }

    /// Refuses `shortcut` for `recordingName` when another of `actions`
    /// already holds it.
    private static func validate(
        _ shortcut: KeyboardShortcuts.Shortcut,
        recordingName: KeyboardShortcuts.Name,
        among actions: [(name: KeyboardShortcuts.Name, label: String)]
    ) -> KeyboardShortcuts.ValidationResult {
        guard let conflictingActionTitle = ShortcutConflictPolicy.conflictingActionTitle(
            for: shortcut,
            recordingName: recordingName,
            among: actions,
            shortcutForName: KeyboardShortcuts.getShortcut(for:)
        ) else {
            return .allow
        }
        return .disallow(reason: String(
            localized: "This keyboard shortcut cannot be used as it’s already used by “\(conflictingActionTitle)”.",
            comment: "Shortcuts settings page: alert shown when the recorded shortcut is held by another action, which the placeholder names."
        ))
    }
}
