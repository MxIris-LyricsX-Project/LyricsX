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
        }
    }

    override func showWindow(_ sender: Any?) {
        super.showWindow(sender)
        // AppKit lists windows in the Window menu by itself, but no panels. It
        // takes the item away as the panel closes.
        if let window {
            NSApp.addWindowsItem(window, title: window.title, filename: false)
        }
    }
}
