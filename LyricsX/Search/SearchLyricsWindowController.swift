import AppKit
import LyricsXFoundation

final class SearchLyricsWindowController: NSWindowController {
    private(set) var viewController: SearchLyricsViewController

    init() {
        let viewController = SearchLyricsViewController(layout: Self.selectedLayout())
        self.viewController = viewController
        let window = NSWindow(contentViewController: viewController)
        window.title = NSLocalizedString("Search Lyrics", comment: "window title")
        // The toolbar carries the panel's controls; the title stays for the
        // Window menu and VoiceOver.
        window.titleVisibility = .hidden
        window.toolbarStyle = .unified
        super.init(window: window)
        applyChrome()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func showWindow(_ sender: Any?) {
        // A panel in the Dock is still open: it keeps its layout and results.
        let wasVisible = window?.isVisible == true || window?.isMiniaturized == true
        // Only while closed: a panel already open keeps its layout, and the
        // switch takes effect the next time it opens.
        if !wasVisible {
            let layout = Self.selectedLayout()
            if layout != viewController.layout {
                install(SearchLyricsViewController(layout: layout))
            }
        }
        super.showWindow(sender)
        viewController.reloadKeyword()
        // Opening the panel puts the cursor in the title field, ready to
        // type; one already open keeps its focus where the user left it.
        if !wasVisible {
            window?.makeFirstResponder(viewController.controls.titleField)
        }
    }

    private static func selectedLayout() -> LyricsSearchPanelLayout {
        LyricsSearchPanelLayout.resolve(from: .standard)
    }

    /// Puts a controller for another layout in the same window. It starts
    /// blank and searches for the playing track when the window shows.
    private func install(_ newViewController: SearchLyricsViewController) {
        // Off the old layout's name first: every frame change below would be
        // saved under it, and that layout would come back in this one's frame.
        window?.setFrameAutosaveName("")
        viewController.tearDown()
        viewController = newViewController
        window?.contentViewController = newViewController
        applyChrome()
    }

    /// The window's toolbar, style, sizes and remembered frame for the
    /// controller's layout; each layout remembers its own frame.
    private func applyChrome() {
        guard let window else { return }
        let layout = viewController.layout
        switch layout {
        case .split:
            // The sidebar runs up under the toolbar, the traffic lights in it.
            window.styleMask.insert(.fullSizeContentView)
        case .stacked:
            window.styleMask.remove(.fullSizeContentView)
        }
        window.toolbar = viewController.makeToolbar()
        window.contentMinSize = SearchLyricsViewController.minimumContentSize(for: layout)
        let autosaveName = "SearchLyricsPanel.\(layout.rawValue)"
        window.setContentSize(SearchLyricsViewController.defaultContentSize(for: layout))
        if !window.setFrameUsingName(autosaveName) {
            window.center()
        }
        // A frame saved before the minimum grew is not held to it.
        let minimumSize = window.contentMinSize
        let contentSize = window.contentRect(forFrameRect: window.frame).size
        if contentSize.width < minimumSize.width || contentSize.height < minimumSize.height {
            window.setContentSize(NSSize(width: max(contentSize.width, minimumSize.width), height: max(contentSize.height, minimumSize.height)))
        }
        window.setFrameAutosaveName(autosaveName)
    }
}
