/// Whether the Search Lyrics panel is rebuilt now in the layout the setting
/// selects, from the state its window is in.
///
/// A panel built in a layout the setting no longer selects is rebuilt in the
/// one it does, open or closed — the setting can change at any time — except
/// while its window is in full screen or minimized in the Dock: rebuilding
/// moves and resizes the window to the other layout's remembered frame,
/// which neither state can take. Such a panel switches once it comes back.
public struct LyricsSearchPanelLayoutSwitch: Equatable, Sendable {
    /// The layout to build the panel's controller in anew, or nil to keep
    /// the controller it has.
    public var layoutToInstall: LyricsSearchPanelLayout?

    public init(
        currentLayout: LyricsSearchPanelLayout,
        selectedLayout: LyricsSearchPanelLayout,
        isWindowInFullScreen: Bool,
        isWindowMiniaturized: Bool
    ) {
        let canTakeAnotherFrame = !isWindowInFullScreen && !isWindowMiniaturized
        layoutToInstall = canTakeAnotherFrame && selectedLayout != currentLayout ? selectedLayout : nil
    }
}
