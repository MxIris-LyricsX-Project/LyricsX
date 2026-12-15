/// Which action already holds a key combination the Shortcuts page is
/// recording, so the page can refuse it: one combination recorded for two
/// actions fires both.
///
/// Generic over the names and shortcuts so the settings module does not depend
/// on KeyboardShortcuts; the page passes `KeyboardShortcuts.Name` and
/// `KeyboardShortcuts.Shortcut`.
public enum ShortcutConflictPolicy {
    /// The first of `names`, other than `recordingName`, that holds `shortcut`.
    ///
    /// - Parameters:
    ///   - names: every action's name, in the page's order, which picks the one
    ///     named when shortcuts recorded before the page refused duplicates
    ///     have one combination held twice.
    ///   - shortcutForName: the shortcut a name holds, `nil` for none.
    public static func conflictingName<Name: Equatable, Shortcut: Equatable>(
        for shortcut: Shortcut,
        recordingName: Name,
        among names: [Name],
        shortcutForName: (Name) -> Shortcut?
    ) -> Name? {
        names.first { name in
            name != recordingName && shortcutForName(name) == shortcut
        }
    }
}

extension ShortcutConflictPolicy {
    /// The action the page names when it refuses `shortcut`: the label beside
    /// the recorder of the first of `actions`, other than `recordingName`, that
    /// holds it, without the colon that ends the label.
    ///
    /// - Parameters:
    ///   - actions: every action's name and the label beside its recorder, in
    ///     the page's order.
    ///   - shortcutForName: the shortcut a name holds, `nil` for none.
    public static func conflictingActionTitle<Name: Equatable, Shortcut: Equatable>(
        for shortcut: Shortcut,
        recordingName: Name,
        among actions: [(name: Name, label: String)],
        shortcutForName: (Name) -> Shortcut?
    ) -> String? {
        let conflictingName = conflictingName(
            for: shortcut,
            recordingName: recordingName,
            among: actions.map(\.name),
            shortcutForName: shortcutForName
        )
        guard let conflictingName,
              let conflictingAction = actions.first(where: { $0.name == conflictingName })
        else { return nil }
        return actionTitle(fromRecorderLabel: conflictingAction.label)
    }

    /// A recorder's label as a sentence quotes it. The labels end in an ASCII
    /// or a full-width colon in some languages and in none in others.
    static func actionTitle(fromRecorderLabel label: String) -> String {
        var title = Substring(label)
        while let lastCharacter = title.last, lastCharacter == ":" || lastCharacter == "：" || lastCharacter.isWhitespace {
            title.removeLast()
        }
        return String(title)
    }
}
