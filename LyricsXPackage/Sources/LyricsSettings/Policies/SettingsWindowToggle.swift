/// What the global shortcut for the settings window does to it.
public enum SettingsWindowToggle {
    public enum Action: Equatable, Sendable {
        /// Shows the window, bringing it forward.
        case show
        /// Closes the window.
        case close
    }

    /// Closes the window while it is on screen, except while a sheet is open
    /// on it: the sheet stores its fields only when it is ended, so closing
    /// the window under it would lose what is typed there. The close button
    /// and ⌘W cannot close the window then either; the shortcut brings it
    /// forward instead, sheet and all.
    public static func action(isWindowVisible: Bool, hasAttachedSheet: Bool) -> Action {
        isWindowVisible && !hasAttachedSheet ? .close : .show
    }
}
