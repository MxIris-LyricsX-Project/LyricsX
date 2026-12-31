import AppKit
import Combine
import LyricsAppCore
import LyricsSettings
import LyricsUtilities
import MusicPlayer

class LyricsHUDViewController: NSViewController, NSWindowDelegate, ScrollLyricsViewDelegate, DragNDropDelegate {
    @IBOutlet var dragNDropView: DragNDropView!
    @IBOutlet var lyricsScrollView: ScrollLyricsView!
    @IBOutlet var noLyricsLabel: LyricsPlaceholderTextField!

    @IBOutlet var lyricsScrollViewTopMargin: NSLayoutConstraint!
    @IBOutlet var lyricsScrollViewLeftMargin: NSLayoutConstraint!

    @objc dynamic var isTracking = true {
        didSet {
            if !oldValue, isTracking {
                displayLyrics()
            }
        }
    }

    private var isWillTerminate = false

    @Dependency(\.lyricsPlayback) private var lyricsPlayback

    private var cancelBag = Set<AnyCancellable>()

    override func awakeFromNib() {
        super.awakeFromNib()

        view.window?.do {
            $0.title = NSLocalizedString("Lyrics Window", comment: "Title of the lyrics window.")
            $0.titlebarAppearsTransparent = true
//            $0.titleVisibility = .hidden
            $0.styleMask.insert(.borderless)
            $0.delegate = self
        }
        // swiftlint:disable:next force_cast
        let accessory = NSStoryboard.main!.instantiateController(withIdentifier: .lyricsHUDAccessory) as! LyricsHUDAccessoryViewController
        accessory.layoutAttribute = .right
        // Force Storyboard to connect outlets before applying the initial control state.
        _ = accessory.view
        view.window?.addTitlebarAccessoryViewController(accessory)
        accessory.applyLockState()

        dragNDropView.dragDelegate = self
        lyricsScrollView.lyricsViewDelegate = self
        noLyricsLabel.contextMenuProvider = { [weak self] _ in
            self?.lyricsViewContextMenu()
        }
        // Locals: `awakeFromNib` is not isolated to the main actor, and a
        // stored property of this view controller is.
        @Dependency(\.lyricsPlayback) var lyricsPlayback
        lyricsScrollView.setupTextContents(lyrics: lyricsPlayback.currentLyrics)

        @Dependency(\.settingsSnapshot) var settingsSnapshot
        // Each publisher sends the current value first, then every change, on
        // the main thread, where preferences are written.
        settingsSnapshot.publisher(for: \.lyricsWindow.lyricsWindowFontName)
            .assign(to: \.fontName, on: lyricsScrollView)
            .store(in: &cancelBag)
        settingsSnapshot.publisher(for: \.lyricsWindow.lyricsWindowFontSize)
            .map { CGFloat($0) }
            .assign(to: \.fontSize, on: lyricsScrollView)
            .store(in: &cancelBag)
        settingsSnapshot.colorPublisher(for: \.lyricsWindow.lyricsWindowTextColor)
            .assign(to: \.textColor, on: lyricsScrollView)
            .store(in: &cancelBag)
        settingsSnapshot.colorPublisher(for: \.lyricsWindow.lyricsWindowHighlightColor)
            .assign(to: \.highlightColor, on: lyricsScrollView)
            .store(in: &cancelBag)
        settingsSnapshot.publisher(for: \.lyricsWindow.lyricsWindowFontSize)
            .sink { [unowned self] lyricsWindowFontSize in
                let fontSize = CGFloat(lyricsWindowFontSize)
                self.lyricsScrollViewTopMargin.constant = fontSize
                self.lyricsScrollViewLeftMargin.constant = fontSize
                self.displayLyrics(animation: false)
            }
            .store(in: &cancelBag)

        lyricsPlayback.currentLyricsPublisher
            .signal()
            .receive(on: DispatchQueue.main)
            .invoke(LyricsHUDViewController.lyricsChanged, weaklyOn: self)
            .store(in: &cancelBag)
        lyricsPlayback.currentLineIndexPublisher
            .receive(on: DispatchQueue.main)
            .sink { [unowned self] _ in
                self.displayLyrics()
            }.store(in: &cancelBag)

        observeNotification(
            name: NSScrollView.willStartLiveScrollNotification,
            object: lyricsScrollView,
            queue: .main
        ) { [unowned self] _ in self.isTracking = false }
        NotificationCenter.default.addObserver(self, selector: #selector(applicationWillTerminate(_:)), name: NSApplication.willTerminateNotification, object: nil)
    }

    override func viewWillAppear() {
        noLyricsLabel.isHidden = lyricsPlayback.currentLyrics != nil
        updateBackgroundContextMenu()
        displayLyrics(animation: false)
    }

    // MARK: - Handler

    private func lyricsChanged() {
        DispatchQueue.main.async {
            let newLyrics = self.lyricsPlayback.currentLyrics
            self.lyricsScrollView.setupTextContents(lyrics: newLyrics)
            self.noLyricsLabel.isHidden = newLyrics != nil
            self.updateBackgroundContextMenu()
            self.displayLyrics(animation: false)
        }
    }

    private func updateBackgroundContextMenu() {
        dragNDropView.menu = lyricsViewContextMenu()
    }

    private func displayLyrics(animation: Bool = true) {
        var pos = selectedPlayer.playbackTime
        pos += lyricsPlayback.currentLyrics?.adjustedTimeDelay ?? 0
        lyricsScrollView.highlight(position: pos)
        guard isTracking else {
            return
        }
        if animation {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.3
                context.allowsImplicitAnimation = true
                context.timingFunction = .swiftOut
                self.lyricsScrollView.scroll(position: pos)
            }
        } else {
            lyricsScrollView.scroll(position: pos)
        }
    }

    // MARK: ScrollLyricsViewDelegate

    func doubleClickLyricsLine(at position: TimeInterval) {
        let pos = position - (lyricsPlayback.currentLyrics?.adjustedTimeDelay ?? 0)
        selectedPlayer.playbackTime = pos
        isTracking = true
    }

    func lyricsViewContextMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false

        guard let appDelegate = NSApp.delegate as? AppDelegate else {
            return menu
        }

        let searchItem = menu.addItem(
            withTitle: NSLocalizedString("Search", comment: "Lyrics window context menu"),
            action: #selector(AppDelegate.searchLyrics(_:)),
            keyEquivalent: ""
        )
        searchItem.target = appDelegate
        searchItem.isEnabled = selectedPlayer.currentTrack != nil
        if #available(macOS 11.0, *) {
            searchItem.image = NSImage(
                systemSymbolName: "magnifyingglass",
                accessibilityDescription: searchItem.title
            )
        }

        let editItem = menu.addItem(
            withTitle: NSLocalizedString("Edit", comment: "Lyrics window context menu"),
            action: #selector(AppDelegate.editCurrentLyrics(_:)),
            keyEquivalent: ""
        )
        editItem.target = appDelegate
        editItem.isEnabled = appDelegate.canEditCurrentLyrics
        if #available(macOS 11.0, *) {
            editItem.image = NSImage(
                systemSymbolName: "pencil",
                accessibilityDescription: editItem.title
            )
        }
        if lyricsPlayback.currentLyrics != nil, !editItem.isEnabled {
            editItem.toolTip = NSLocalizedString(
                "Embedded lyrics cannot be edited.",
                comment: "Disabled Edit menu explanation"
            )
        }

        return menu
    }

    func scrollWheelDidStartScroll() {
        isTracking = false
    }

    func scrollWheelDidEndScroll() {}

    // MARK: NSWindowDelegate

    func windowDidResize(_ notification: Notification) {
        DispatchQueue.main.async {
            self.displayLyrics(animation: false)
        }
    }

    // MARK: DragNDropDelegate

    func dragFinished(content: String, filePath: String?) {
        do {
            try lyricsPlayback.importLyrics(content, filePath: filePath)
        } catch {
            let alert = NSAlert(error: error)
            alert.beginSheetModal(for: view.window!)
        }
    }

    func windowWillClose(_ notification: Notification) {
        guard !isWillTerminate else { return }
        defaults[.isShowLyricsHUD] = false
    }

    @objc func applicationWillTerminate(_ notification: Notification) {
        isWillTerminate = true
    }
}

class LyricsHUDAccessoryViewController: NSTitlebarAccessoryViewController {
    @IBOutlet var lockButton: NSButton!

    func applyLockState() {
        setWindowLevel(for: lockButton.state)
    }

    @IBAction func lockAction(_ sender: NSButton) {
        setWindowLevel(for: sender.state)
    }

    private func setWindowLevel(for state: NSControl.StateValue) {
        view.window?.level = state == .on ? .modalPanel : .normal
    }
}
