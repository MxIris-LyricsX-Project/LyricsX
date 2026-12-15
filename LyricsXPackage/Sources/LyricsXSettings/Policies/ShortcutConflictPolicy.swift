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
