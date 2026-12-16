import SwiftUI

/// What every classic settings pane is laid out in: a vertical scroll view
/// that scrolls only when the pane is taller than the window may grow.
///
/// UIFoundation sets a toolbar-style window's height from the page's ideal
/// height, capped at the screen's visible height less room for the title bar
/// and toolbar, and leaves what is past the cap to the page to scroll. The
/// classic panes are grids, which do not scroll on their own, so on a short
/// screen the bottom of a tall pane — the General pane's last row is the
/// settings window's style, the way back to the sidebar style — would be cut
/// off. A scroll view is as tall as its content when the content fits, so the
/// window still takes each pane's height; it does not bounce then, opens at
/// the top and never scrolls sideways.
struct ClassicSettingsPaneScrollView<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        ScrollView(.vertical) {
            content
        }
        .scrollBounceBehavior(.basedOnSize)
    }
}
