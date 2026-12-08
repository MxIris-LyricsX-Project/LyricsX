/// What showing the Search Lyrics panel does to it, from the state its window
/// is in when it is asked to show.
///
/// A panel that is open — on screen, or minimized in the Dock — keeps its
/// results and the field the user was typing in. A panel still built in a
/// layout the setting no longer selects is built anew in the one it does,
/// open or not, as `LyricsSearchPanelLayoutSwitch` decides: the panel follows
/// the setting as it changes, and this catches a change it missed.
/// The cursor goes into the title field of a panel that was closed, and of a
/// controller just built, which has no focus of its own to keep.
public struct LyricsSearchPanelOpening: Equatable, Sendable {
    /// The layout to build the panel's controller in anew, or nil to keep
    /// the controller it has.
    public var layoutToInstall: LyricsSearchPanelLayout?
    public var movesFocusToTitleField: Bool

    public init(
        currentLayout: LyricsSearchPanelLayout,
        selectedLayout: LyricsSearchPanelLayout,
        isWindowVisible: Bool,
        isWindowInFullScreen: Bool,
        isWindowMiniaturized: Bool
    ) {
        let isOpen = isWindowVisible || isWindowMiniaturized
        layoutToInstall = LyricsSearchPanelLayoutSwitch(
            currentLayout: currentLayout,
            selectedLayout: selectedLayout,
            isWindowInFullScreen: isWindowInFullScreen,
            isWindowMiniaturized: isWindowMiniaturized
        ).layoutToInstall
        movesFocusToTitleField = !isOpen || layoutToInstall != nil
    }
}
