/// What becomes of the lyrics panel as the app is launched, when it was open
/// as the app last quit.
///
/// A launch at login is not asked about: nothing comes on screen then.
public enum LyricsPanelRestoration: Equatable, Sendable {
    /// The user opened the app: the panel comes back, in front.
    case restore
    /// LyricsXHelper opened the app because the player was opened: the panel
    /// comes back, and the player the user just opened stays in front.
    case restoreInBackground
    /// The panel was closed.
    case none

    public init(wasPanelOpen: Bool, isLaunchedByHelper: Bool) {
        if !wasPanelOpen {
            self = .none
        } else if isLaunchedByHelper {
            self = .restoreInBackground
        } else {
            self = .restore
        }
    }
}
