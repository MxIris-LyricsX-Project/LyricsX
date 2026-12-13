import AppKit
import Combine
import LyricsXFoundation

final class SearchLyricsWindowController: NSWindowController {
    private(set) var viewController: SearchLyricsViewController
    private var layoutObservation: AnyCancellable?
    private var searchFieldBorderObservation: AnyCancellable?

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
        // The setting through key-value observing, so a `defaults write` made
        // in Terminal arrives as well as a change in the Lab pane; and the
        // window coming back from full screen or the Dock, where a change
        // waits.
        layoutObservation = Publishers.Merge3(
            defaults.publisher(for: .lyricsSearchPanelLayout).map { _ in },
            NotificationCenter.default.publisher(for: NSWindow.didExitFullScreenNotification, object: window).map { _ in },
            NotificationCenter.default.publisher(for: NSWindow.didDeminiaturizeNotification, object: window).map { _ in }
        )
        .receive(on: DispatchQueue.main)
        .sink { [weak self] in
            self?.followSelectedLayout()
        }
        // The stacked layout's search field border, a hidden setting for
        // comparing the two: a new toolbar shows a change at once.
        searchFieldBorderObservation = defaults.publisher(for: .lyricsSearchPanelSearchFieldBorder)
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self, let window = self.window, viewController.layout == .stacked else { return }
                window.toolbar = viewController.makeToolbar()
            }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func showWindow(_ sender: Any?) {
        // A closed panel opens with the cursor in its title field; an open
        // one — minimized in the Dock included — keeps its results and its
        // focus. Either takes up a layout the setting changed to, should
        // `followSelectedLayout()` have missed the change.
        let opening = LyricsSearchPanelOpening(
            currentLayout: viewController.layout,
            selectedLayout: Self.selectedLayout(),
            isWindowVisible: window?.isVisible == true,
            isWindowInFullScreen: window?.styleMask.contains(.fullScreen) == true,
            isWindowMiniaturized: window?.isMiniaturized == true
        )
        if let layout = opening.layoutToInstall {
            install(SearchLyricsViewController(layout: layout))
        }
        super.showWindow(sender)
        viewController.reloadKeyword()
        if opening.movesFocusToTitleField {
            window?.makeFirstResponder(viewController.controls.titleField)
        }
    }

    private static func selectedLayout() -> LyricsSearchPanelLayout {
        LyricsSearchPanelLayout.resolve(from: .standard)
    }

    /// Rebuilds the panel in the layout the setting now selects, unless its
    /// window is in full screen or in the Dock (see
    /// `LyricsSearchPanelLayoutSwitch`). The new layout's controller starts
    /// blank, so it searches for the playing track and takes the cursor into
    /// its title field, as opening does — whether or not the panel is open: a
    /// panel in a hidden app is not visible either, and a closed one spends
    /// no more than one search.
    private func followSelectedLayout() {
        guard let window else { return }
        let layoutSwitch = LyricsSearchPanelLayoutSwitch(
            currentLayout: viewController.layout,
            selectedLayout: Self.selectedLayout(),
            isWindowInFullScreen: window.styleMask.contains(.fullScreen),
            isWindowMiniaturized: window.isMiniaturized
        )
        guard let layout = layoutSwitch.layoutToInstall else { return }
        install(SearchLyricsViewController(layout: layout))
        viewController.reloadKeyword()
        window.makeFirstResponder(viewController.controls.titleField)
    }

    /// Puts a controller for another layout in the same window. It starts
    /// blank; the caller has it search for the playing track.
    private func install(_ newViewController: SearchLyricsViewController) {
        // Off the old layout's name first: every frame change below would be
        // saved under it, and that layout would come back in this one's frame.
        window?.setFrameAutosaveName("")
        // A field still being edited goes with the old layout; its field
        // editor must not stay behind in the window.
        window?.endEditing(for: nil)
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
