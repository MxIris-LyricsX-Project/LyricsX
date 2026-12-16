import Foundation

/// How the Lyrics Window page shows its switch for the Apple Music-style
/// window.
public struct AppleMusicLyricsWindowSwitchState: Equatable, Sendable {
    /// Whether the switch can be used.
    public var isToggleEnabled: Bool
    /// Whether the switch says it needs a newer macOS.
    public var showsSystemRequirement: Bool

    public init(isToggleEnabled: Bool, showsSystemRequirement: Bool) {
        self.isToggleEnabled = isToggleEnabled
        self.showsSystemRequirement = showsSystemRequirement
    }
}

/// The rule of the Lyrics Window page's switch for the Apple Music-style
/// window (`Settings.LyricsWindow.useAppleMusicLyricsWindow`).
public enum AppleMusicLyricsWindowSwitchPolicy {
    /// Whether this system can show the Apple Music-style window, which is
    /// built on macOS 15 API.
    public static var isAvailableOnThisSystem: Bool {
        if #available(macOS 15, *) {
            true
        } else {
            false
        }
    }

    /// How the switch shows, given whether the system can show the window at
    /// all (`isAvailableOnThisSystem`, passed in so that both sides of the
    /// gate can be tested on one system). Below macOS 15 the switch is
    /// off-limits and says why.
    public static func switchState(isAvailable: Bool) -> AppleMusicLyricsWindowSwitchState {
        AppleMusicLyricsWindowSwitchState(isToggleEnabled: isAvailable, showsSystemRequirement: !isAvailable)
    }
}
