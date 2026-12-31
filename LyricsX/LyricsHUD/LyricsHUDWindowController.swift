import AppKit
import LyricsFoundation
import UIFoundation

final class LyricsHUDWindowController: NSWindowController, NSWindowDelegate, StoryboardWindowController {
    override func windowDidLoad() {
        super.windowDidLoad()

        if let window {
            LyricsHUDWindowConfiguration.apply(to: window)
            // See the Apple Music style panel: `isShowLyricsHUD` brings it back.
            window.isRestorable = false
            // AppKit leaves a panel out of the Window menu.
            window.isExcludedFromWindowsMenu = false
        }
    }
}
