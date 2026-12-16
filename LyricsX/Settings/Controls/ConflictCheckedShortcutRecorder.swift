import KeyboardShortcuts
import LyricsXSettings
import SwiftUI

/// A recorder for one global shortcut that refuses a combination another
/// action already holds, naming that action: one combination held by two
/// actions fired both.
///
/// The recorders read and write KeyboardShortcuts' own storage under the
/// names in `KeyboardShortcutNames.swift`, as the old pane's did, so the
/// shortcuts the user recorded stay where they were. Which action is named is
/// `ShortcutConflictPolicy`'s, tested in `LyricsXSettingsTests`, among
/// `SettingsShortcutActions.all`. The label is the layout's, as a
/// `Recorder`'s.
struct ConflictCheckedShortcutRecorder<Label: View>: View {
    private let name: KeyboardShortcuts.Name

    private let label: Label

    init(for name: KeyboardShortcuts.Name, @ViewBuilder label: () -> Label) {
        self.name = name
        self.label = label()
    }

    var body: some View {
        KeyboardShortcuts.Recorder(for: name) {
            label
        }
        .shortcutValidation { shortcut in
            Self.validate(shortcut, recordingName: name, among: SettingsShortcutActions.all)
        }
    }

    /// Refuses `shortcut` for `recordingName` when another of `actions`
    /// already holds it.
    private static func validate(
        _ shortcut: KeyboardShortcuts.Shortcut,
        recordingName: KeyboardShortcuts.Name,
        among actions: [SettingsShortcutActions.Action]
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

/// The global shortcuts the settings list, in their order, each with the
/// label beside its recorder: the one table both window styles lay out.
enum SettingsShortcutActions {
    /// A global shortcut's name, and the label beside its recorder, which the
    /// refusal also quotes.
    typealias Action = (name: KeyboardShortcuts.Name, label: String)

    /// The actions in the order the settings list them, each with the label
    /// beside its recorder.
    static var all: [Action] {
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
            (.togglePreferences, String(localized: "Show / Hide settings window:", comment: "Shortcuts settings page: label of a shortcut recorder.")),
        ]
    }
}
