/// What showing the Search Lyrics panel does to it, from the state its window
/// is in when it is asked to show.
///
/// A panel that is open — on screen, or minimized in the Dock — stays as it
/// is: its layout, its results, and the field the user was typing in. Only a
/// closed panel takes up a layout the switch has changed to, and only a
/// closed one has the cursor put in its title field as it opens.
public struct LyricsSearchPanelOpening: Equatable, Sendable {
    /// The layout to build the panel's controller in anew, or nil to keep
    /// the controller it has.
    public var layoutToInstall: LyricsSearchPanelLayout?
    public var movesFocusToTitleField: Bool

    public init(
        currentLayout: LyricsSearchPanelLayout,
        selectedLayout: LyricsSearchPanelLayout,
        isWindowVisible: Bool,
        isWindowMiniaturized: Bool
    ) {
        let isOpen = isWindowVisible || isWindowMiniaturized
        layoutToInstall = !isOpen && selectedLayout != currentLayout ? selectedLayout : nil
        movesFocusToTitleField = !isOpen
    }
}
