import AppKit
import LyricsAppleMusicUI
import LyricsAppCore
import Combine
import KeyboardShortcuts
import LyricsFoundation
import LyricsSettings
import LyricsUtilities
import MusicKit
import MusicPlayer
import OpenCC
import Sparkle
import Semver
import FoundationToolbox

@NSApplicationMain
@Loggable(subsystem: "com.JH.LyricsX.diagnostics", category: "AppDelegate")
class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation, NSMenuDelegate {
    static var shared: AppDelegate { NSApplication.shared.delegate as! AppDelegate }

    @Dependency(\.settings) private var settings

    /// For the lyrics storage paths, read on `DispatchQueue.lyricsDisplay`
    /// as well as here, and for the reads and subscriptions of delegate
    /// methods that are not isolated to the main actor.
    @Dependency(\.settingsSnapshot) private var settingsSnapshot
    @Dependency(\.lyricsPlayback) private var lyricsPlayback

    private var settingsObservations = Set<AnyCancellable>()

    /// The status menu's lyrics offset row, which lines its label up with the
    /// menu's titles by itself.
    @IBOutlet var lyricsOffsetView: TitleAlignedMenuItemView!
    @IBOutlet var lyricsOffsetTextField: NSTextField!
    @IBOutlet var lyricsOffsetStepper: NSStepper!
    @IBOutlet var statusBarMenu: NSMenu!

    private var localLyricsMenuController: LocalLyricsMenuController?
    private let lyricsExportController = LyricsExportController()

    /// The status menu items that switch the menu bar lyrics and the desktop
    /// lyrics on and off. Their items do not retain them.
    private var statusMenuSwitches: [MenuItemSwitch] = []

    private lazy var updateController = SPUStandardUpdaterController(updaterDelegate: self, userDriverDelegate: self)

    var firstLaunchForShouldHanlderReopen: Bool = true

    var karaokeLyricsWC: KaraokeLyricsWindowController?

    lazy var searchLyricsWC: SearchLyricsWindowController = .init()

    lazy var lyricsHUD: LyricsHUDWindowController = .create()

    private var activeLyricsHUD: NSWindowController?
    private var lyricsHUDCloseObserver: NSObjectProtocol?

    private var lyricsCandidateSwitchCancellable: AnyCancellable?

    private func openLyricsHUD() {
        // Create the Apple Music lyrics window lazily, only when actually
        // opened, and release it again on close (see `releaseActiveLyricsHUD`).
        // Users who never open it keep no SwiftUI hosting view or 30fps refresh
        // timer alive in the background. `lyricsHUD` stays a cached lazy
        // property (lightweight) and is reused across opens.
        let hud: NSWindowController
        if settingsSnapshot.current.lyricsWindow.useAppleMusicLyricsWindow {
            hud = AppleMusicLyrics.WindowController()
        } else {
            hud = lyricsHUD
        }
        hud.showWindow(nil)
        activeLyricsHUD = hud
        observeLyricsHUDClose(hud)
    }

    /// Drop the strong reference to the HUD when its window closes (e.g. via the
    /// window's own close button) so the Apple Music window's controller,
    /// SwiftUI hosting view and 30fps timer are deallocated instead of lingering.
    /// `lyricsHUD` has its own lazy owner and merely loses the `activeLyricsHUD`
    /// pointer here.
    private func observeLyricsHUDClose(_ hud: NSWindowController) {
        if let observer = lyricsHUDCloseObserver {
            NotificationCenter.default.removeObserver(observer)
            lyricsHUDCloseObserver = nil
        }
        guard let window = hud.window else { return }
        lyricsHUDCloseObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification,
            object: window,
            queue: .main
        ) { [weak self] _ in
            self?.releaseActiveLyricsHUD()
        }
    }

    private func releaseActiveLyricsHUD() {
        if let observer = lyricsHUDCloseObserver {
            NotificationCenter.default.removeObserver(observer)
            lyricsHUDCloseObserver = nil
        }
        activeLyricsHUD = nil
    }

    /// The settings window, in the style the settings ask for. A new style
    /// replaces it rather than changing it (`rebuildSettingsWindow(style:)`):
    /// the window reads its style once, as it is built.
    lazy var settingsWindowController = LyricsXSettingsWindowController(style: settingsWindowStyleAtLaunch())

    func applicationDidFinishLaunching(_ aNotification: Notification) {
        #if DEBUG
        let runtimeConfiguration = LyricsAppConfiguration.development
        #else
        let runtimeConfiguration = LyricsAppConfiguration.production
        #endif
        LyricsAppRuntime.configure(
            configuration: runtimeConfiguration,
            environment: LyricsAppEnvironment(
                convertChineseText: { ChineseConverter.shared?.convert($0) ?? $0 },
                terminateApplication: {
                    if Thread.isMainThread {
                        MainActor.assumeIsolated {
                            NSApplication.shared.terminate(nil)
                        }
                    } else {
                        DispatchQueue.main.async {
                            MainActor.assumeIsolated {
                                NSApplication.shared.terminate(nil)
                            }
                        }
                    }
                }
            )
        )
        UserDefaultsMigrator.shared.migrateFromSandboxIfNeeded()
        // Both migrations read raw persisted values, so they have to run before
        // `register(defaults:)` puts fallbacks in front of them.
        UserDefaultsMigrator.shared.migrateSourceOrderingModeIfNeeded()
        registerUserDefaults()
        // After both UserDefaults migrations, which the settings migration
        // copies from, and before LyricsPlaybackCoordinator, the first to read
        // a setting. SettingsAccess is main-actor isolated, and this delegate
        // method always runs on the main thread.
        MainActor.assumeIsolated { loadSettings() }

        // Resolving the coordinator only creates it. Starting it is a step of
        // its own, because it waits for the lyrics display queue, which must
        // not happen while the dependency is being resolved.
        let controller = lyricsPlayback
        controller.start()

        karaokeLyricsWC = KaraokeLyricsWindowController()
        karaokeLyricsWC?.showWindow(nil)

        MenuBarLyricsController.shared.statusBarMenu = statusBarMenu
        statusBarMenu.delegate = self
        localLyricsMenuController = LocalLyricsMenuController(statusBarMenu: statusBarMenu)
        // SettingsAccess is main-actor isolated, and this delegate method
        // always runs on the main thread.
        MainActor.assumeIsolated { setUpStatusMenuSwitches() }

        // The stepper only says which way to step: it rests at 0, a click moves
        // it to 1 or -1, and `lyricsOffsetStepperClicked(_:)` takes that step
        // and puts it back. Bound to the offset, it added its increment, so an
        // offset the lyrics came with (Kugou's 51 ms) never stepped back to 0.
        lyricsOffsetStepper.minValue = -1
        lyricsOffsetStepper.maxValue = 1
        lyricsOffsetStepper.increment = 1
        lyricsOffsetStepper.valueWraps = false
        lyricsOffsetStepper.integerValue = 0
        lyricsOffsetStepper.target = self
        lyricsOffsetStepper.action = #selector(lyricsOffsetStepperClicked(_:))

        // The storyboard has the field read-only, as it has been since the row
        // was added. It takes a typed offset when editing ends, with Return or a
        // click elsewhere: a half-typed number such as "-" is not one yet.
        lyricsOffsetTextField.isSelectable = true
        lyricsOffsetTextField.isEditable = true
        lyricsOffsetTextField.bind(
            .value,
            to: controller,
            withKeyPath: #keyPath(LyricsPlaybackCoordinator.lyricsOffset)
        )

        // KeyboardShortcuts is main-actor isolated, and this delegate method
        // always runs on the main thread.
        MainActor.assumeIsolated { setupShortcuts() }
        observeLyricsCandidateSwitches()

        NSRunningApplication.runningApplications(withBundleIdentifier: lyricsXHelperIdentifier).forEach { $0.terminate() }

        // After an update the desktop widgets are still answered by the old
        // version's widget extension until something ends it.
        DispatchQueue.global(qos: .utility).async {
            StaleWidgetExtensionTerminator().terminateStaleProcesses()
        }

        // Mirror the keys LyricsXHelper reads from the shared suite. Cocoa
        // Bindings to a bare UserDefaults instance was not reliable — it never
        // actually pushed values into the suite, so the helper read a
        // stale/absent value and exited. The publishers send the current value
        // at launch and keep the suite in sync as the user toggles the
        // preference.
        settingsSnapshot.publisher(for: \.general.launchAndQuitWithPlayer)
            .sink { launchAndQuitWithPlayer in
                sharedDefaults[.helperLaunchAndQuitWithPlayer] = launchAndQuitWithPlayer
            }
            .store(in: &settingsObservations)
        settingsSnapshot.publisher(for: \.general.preferredPlayerIndex)
            .sink { preferredPlayerIndex in
                sharedDefaults[.helperPreferredPlayerIndex] = preferredPlayerIndex
            }
            .store(in: &settingsObservations)
        // The helper starts the app when the player launches only while it is
        // a login item. Registering follows the setting rather than the
        // switch, so choosing Automatic, which turns the setting off,
        // unregisters it too.
        settingsSnapshot.launchAndQuitWithPlayerChanges
            .sink { launchAndQuitWithPlayer in
                HelperLoginItem.setRegistered(launchAndQuitWithPlayer)
            }
            .store(in: &settingsObservations)

        updateController.updater.checkForUpdatesInBackground()

        // Flipping the beta toggle should take effect immediately. Sparkle
        // re-evaluates allowedChannels(for:) on every feed parse, so kicking
        // a background check is enough — no feed-URL swap required.
        settingsSnapshot.changes(of: \.general.receiveBetaUpdates)
            .sink { [weak self] in
                self?.updateController.updater.checkForUpdatesInBackground()
            }
            .store(in: &settingsObservations)

        settingsSnapshot.publisher(for: \.menuBar.touchBarLyricsEnabled)
            .sink { touchBarLyricsEnabled in
                if touchBarLyricsEnabled, TouchBarLyricsController.shared == nil {
                    TouchBarLyricsController.shared = TouchBarLyricsController()
                } else if !touchBarLyricsEnabled, TouchBarLyricsController.shared != nil {
                    TouchBarLyricsController.shared = nil
                }
            }
            .store(in: &settingsObservations)

        // A new style needs a new window, built on the next turn of the main
        // queue: the change comes from the style menu in the window itself,
        // which is still handling the click, and closing the window under it
        // would take its views apart in the middle of a SwiftUI update.
        settingsSnapshot.settingsWindowStyleChanges
            .sink { [weak self] style in
                DispatchQueue.main.async {
                    self?.rebuildSettingsWindow(style: style)
                }
            }
            .store(in: &settingsObservations)

        DispatchQueue.main.async { [self] in
            if defaults[.isShowLyricsHUD] {
                openLyricsHUD()
            }
        }

        #if DEBUG
        openSettingsPageNamedAtLaunch()
        #endif
    }

    #if DEBUG
    /// Opens the settings window on the page the `-LyricsXOpenSettingsPage`
    /// launch argument names, so a page can be checked from a screenshot
    /// without clicking through the menu bar. It takes the id of a page of
    /// either style; the window shows the page of its own style that holds
    /// the same settings. Debug builds only.
    private func openSettingsPageNamedAtLaunch() {
        guard let pageName = UserDefaults.standard.string(forKey: "LyricsXOpenSettingsPage") else {
            return
        }
        guard let page = SettingsWindowPageMapping.page(named: pageName) else {
            #log(.error, "-LyricsXOpenSettingsPage names no settings page: \(pageName, privacy: .public)")
            return
        }
        settingsWindowController.show(page: page)
    }
    #endif

    /// The style of the settings window built at launch: the stored one, or,
    /// in Debug builds, the one the `-LyricsXSettingsWindowStyle` launch
    /// argument names — for screenshots of either style. The argument leaves
    /// the setting as it is, and a window built again after the setting
    /// changes takes the setting's style.
    private func settingsWindowStyleAtLaunch() -> SettingsWindowStyle {
        #if DEBUG
        if let styleName = UserDefaults.standard.string(forKey: "LyricsXSettingsWindowStyle") {
            if let style = SettingsWindowStyle(rawValue: styleName) {
                return style
            }
            #log(.error, "-LyricsXSettingsWindowStyle names no style: \(styleName, privacy: .public)")
        }
        #endif
        return settingsSnapshot.current.general.settingsWindowStyle
    }

    /// Replaces the settings window with one in `style`. A window that was on
    /// screen is shown again, on the page holding the settings it showed.
    /// Closing it first ends editing in it, so its pages store what is typed
    /// in them.
    private func rebuildSettingsWindow(style: SettingsWindowStyle) {
        let previousController = settingsWindowController
        guard previousController.style != style else { return }
        let page = previousController.currentPage
        let wasOnScreen = previousController.isWindowLoaded && previousController.window?.isVisible == true
        if previousController.isWindowLoaded {
            previousController.close()
        }
        settingsWindowController = LyricsXSettingsWindowController(style: style)
        if wasOnScreen {
            settingsWindowController.show(page: page)
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if firstLaunchForShouldHanlderReopen {
            firstLaunchForShouldHanlderReopen = false
            return false
        }
        settingsWindowController.showWindow(nil)
        return true
    }

    func applicationWillTerminate(_ aNotification: Notification) {
        performOnLyricsDisplayQueue {
            if lyricsPlayback.currentLyrics?.metadata.needsPersist == true {
                lyricsPlayback.currentLyrics?.persist()
            }
            lyricsPlayback.retireWidgetSnapshot()
        }
        let generalSettings = settingsSnapshot.current.general
        if generalSettings.launchAndQuitWithPlayer {
            let url = Bundle.main.bundleURL
                .appendingPathComponent("Contents/Library/LoginItems/LyricsXHelper.app")
            // Write everything the helper reads at launch right before spawning
            // it, then flush — don't rely on cfprefsd having the latest values
            // batched when this process dies.
            sharedDefaults[.helperLaunchAndQuitWithPlayer] = generalSettings.launchAndQuitWithPlayer
            sharedDefaults[.helperPreferredPlayerIndex] = generalSettings.preferredPlayerIndex
            sharedDefaults[.launchHelperTime] = Date()
            sharedDefaults.synchronize()

            // `openApplication` is asynchronous and we're seconds away from
            // process death — block briefly so the LaunchServices request
            // actually leaves this process before NSApp.terminate proceeds.
            let semaphore = DispatchSemaphore(value: 0)
            NSWorkspace.shared.openApplication(at: url, configuration: .init()) { application, error in
                if let error = error {
                    log("launch LyricsX Helper failed. reason: \(error)")
                } else {
                    log("launch LyricsX Helper succeed.")
                }
                semaphore.signal()
            }
            _ = semaphore.wait(timeout: .now() + .milliseconds(500))
        }
        // Auto-save waits a second after the last edit; write now so a change
        // made just before quitting is not lost. SettingsAccess is main-actor
        // isolated, and this delegate method always runs on the main thread.
        MainActor.assumeIsolated { settings.flushSynchronously() }
    }

    /// Reads `Settings.json`, or migrates the preferences from this app's
    /// `UserDefaults` domain the first time, and logs which it was.
    @MainActor
    private func loadSettings() {
        let result = settings.load(legacyDomainName: Settings.applicationDirectoryName)
        switch result {
        case .loaded:
            #log(.info, "Settings loaded from Settings.json")
        case .migrated(let copiedKeyCount, let skippedKeys):
            #log(.info, "Settings migrated from UserDefaults (copied: \(copiedKeyCount, privacy: .public), skipped: \(skippedKeys, privacy: .public))")
        case .recoveredFromUnreadableFile(let movedTo, let copiedKeyCount):
            #log(.error, "Settings.json was unreadable; kept it at \(movedTo?.path ?? "nowhere", privacy: .public) and migrated from UserDefaults again (copied: \(copiedKeyCount, privacy: .public))")
        }
    }

    /// Gives the status menu's two switches their checkmarks from the
    /// settings, and has choosing one flip its setting.
    @MainActor
    private func setUpStatusMenuSwitches() {
        guard let menuBarLyricsItem = statusBarMenu.item(withTag: StatusMenuItemTag.menuBarLyricsEnabled),
              let desktopLyricsItem = statusBarMenu.item(withTag: StatusMenuItemTag.desktopLyricsEnabled)
        else {
            #log(.error, "The status menu has no menu bar lyrics or desktop lyrics item.")
            return
        }
        statusMenuSwitches = [
            MenuItemSwitch(
                menuItem: menuBarLyricsItem,
                isOn: settingsSnapshot.publisher(for: \.menuBar.menuBarLyricsEnabled)
            ) { [settings] in
                settings.menuBar.menuBarLyricsEnabled.toggle()
            },
            MenuItemSwitch(
                menuItem: desktopLyricsItem,
                isOn: settingsSnapshot.publisher(for: \.desktopLyrics.desktopLyricsEnabled)
            ) { [settings] in
                settings.desktopLyrics.desktopLyricsEnabled.toggle()
            },
        ]
    }

    @MainActor
    private func setupShortcuts() {
        performOnKeyDown(of: .toggleMenuBarLyrics) { [settings] in settings.menuBar.menuBarLyricsEnabled.toggle() }
        performOnKeyDown(of: .toggleKaraokeLyrics) { [settings] in settings.desktopLyrics.desktopLyricsEnabled.toggle() }
        performOnKeyDown(of: .showLyricsWindow) { [unowned self] in showLyricsHUD(nil) }
        performOnKeyDown(of: .increaseOffset) { [unowned self] in increaseOffset(nil) }
        performOnKeyDown(of: .decreaseOffset) { [unowned self] in decreaseOffset(nil) }
        performOnKeyDown(of: .writeToiTunes) { [unowned self] in writeToiTunes(nil) }
        performOnKeyDown(of: .wrongLyrics) { [unowned self] in wrongLyrics(nil) }
        performOnKeyDown(of: .nextLyricsCandidate) { [unowned self] in nextLyricsCandidate(nil) }
        performOnKeyDown(of: .searchLyrics) { [unowned self] in searchLyrics(nil) }
        performOnKeyDown(of: .togglePreferences) { [unowned self] in toggleSettings(nil) }
    }

    /// Runs `action` every time the shortcut named `shortcutName` is pressed,
    /// for as long as the app runs. The listener follows whatever shortcut the
    /// user records under that name, and stays idle while none is set.
    ///
    /// Built on `KeyboardShortcuts.events(_:for:)` rather than `onKeyDown(for:)`,
    /// which the library documents as due to be deprecated.
    @MainActor
    private func performOnKeyDown(of shortcutName: KeyboardShortcuts.Name, action: @escaping @MainActor () -> Void) {
        Task {
            for await _ in KeyboardShortcuts.events(.keyDown, for: shortcutName) {
                action()
            }
        }
    }

    // MARK: - NSMenuDelegate

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(writeToiTunes(_:))?:
            return selectedPlayer.name == .appleMusic && lyricsPlayback.currentLyrics != nil
        case #selector(writeToLRC(_:))?, #selector(writeToLRCX(_:))?:
            return lyricsExportController.canExport
        case #selector(searchLyrics(_:))?:
            return selectedPlayer.currentTrack != nil
        case #selector(nextLyricsCandidate(_:))?:
            return selectedPlayer.currentTrack != nil
        default:
            return true
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.item(withTag: 202)?.isEnabled = lyricsPlayback.currentLyrics != nil
    }

    func menuWillOpen(_ menu: NSMenu) {
        if menu === statusBarMenu {
            localLyricsMenuController?.refresh()
        }
    }

    // MARK: - Menubar Action

    @IBAction func showLyricsHUD(_ sender: Any?) {
        let isWindowVisible = activeLyricsHUD?.window?.isVisible ?? false
        let presentationAction = LyricsWindowPresentationDecision.action(
            isWindowVisible: isWindowVisible,
            isApplicationActive: NSApp.isActive
        )
        switch presentationAction {
        case .show, .bringToFront:
            if let activeLyricsHUD {
                activeLyricsHUD.showWindow(nil)
            } else {
                openLyricsHUD()
            }
            defaults[.isShowLyricsHUD] = true
            NSApp.activate(ignoringOtherApps: true)
        case .close:
            activeLyricsHUD?.close()
            activeLyricsHUD = nil
            defaults[.isShowLyricsHUD] = false
        }
    }

    @IBAction func aboutLyricsXAction(_ sender: Any) {
        if #available(OSX 10.13, *) {
            let channel = "GitHub"
            let versionString = "\(channel) Version \(Bundle.main.semanticVersion ?? "Unknown")"
            NSApp.orderFrontStandardAboutPanel(options: [.applicationVersion: versionString])
        } else {
            NSApp.orderFrontStandardAboutPanel(sender)
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    @IBAction func showSettings(_ sender: Any?) {
        settingsWindowController.showWindow(nil)
    }

    @objc func toggleSettings(_ sender: Any?) {
        settingsWindowController.toggle()
    }

    @IBAction func checkUpdateAction(_ sender: Any) {
        updateController.checkForUpdates(sender)
    }

    @IBAction func increaseOffset(_ sender: Any?) {
        stepLyricsOffset(.increase)
    }

    @IBAction func decreaseOffset(_ sender: Any?) {
        stepLyricsOffset(.decrease)
    }

    @objc private func lyricsOffsetStepperClicked(_ stepper: NSStepper) {
        let stepperValue = stepper.integerValue
        stepper.integerValue = 0
        if stepperValue > 0 {
            stepLyricsOffset(.increase)
        } else if stepperValue < 0 {
            stepLyricsOffset(.decrease)
        }
    }

    private func stepLyricsOffset(_ direction: LyricsOffsetStepPolicy.Direction) {
        let controller = lyricsPlayback
        controller.lyricsOffset = LyricsOffsetStepPolicy.offset(steppedFrom: controller.lyricsOffset, direction: direction)
    }

    @IBAction func showCurrentLyricsInFinder(_ sender: Any?) {
        let localURL = performOnLyricsDisplayQueue { () -> URL? in
            guard let lyrics = lyricsPlayback.currentLyrics else {
                return nil
            }
            if lyrics.metadata.needsPersist {
                lyrics.persist()
            }
            return lyrics.metadata.localURL
        }
        guard let localURL else {
            return
        }
        NSWorkspace.shared.activateFileViewerSelecting([localURL])
    }

    @IBAction func writeToiTunes(_ sender: Any?) {
        guard let track = selectedPlayer.currentTrack else {
            return
        }
        lyricsPlayback.writeLyricsToMusic(for: track, automatically: false)
    }

    @IBAction func writeToLRC(_ sender: Any?) {
        lyricsExportController.export(as: .lrc)
    }

    @IBAction func writeToLRCX(_ sender: Any?) {
        lyricsExportController.export(as: .lrcx)
    }

    @IBAction func searchLyrics(_ sender: Any?) {
        searchLyricsWC.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    var canEditCurrentLyrics: Bool {
        let lyrics = lyricsPlayback.currentLyrics
        let track = selectedPlayer.currentTrack
        let canCreateBlankFile = track.flatMap {
            settingsSnapshot.lyricsSavingDestination(
                title: $0.title,
                artist: $0.artist
            )
        } != nil
        return LyricsEditingPolicy.canEdit(
            hasLyrics: lyrics != nil,
            hasLocalFile: lyrics?.metadata.localURL != nil,
            canPersist: lyrics?.metadata.needsPersist == true,
            canCreateBlankFile: canCreateBlankFile
        )
    }

    @IBAction func editCurrentLyrics(_ sender: Any?) {
        guard let track = selectedPlayer.currentTrack else {
            return
        }

        enum ExistingLyricsEditTarget {
            case noLyrics
            case file(URL, URL?)
            case unavailable
        }

        let existingLyricsTarget = performOnLyricsDisplayQueue { () -> ExistingLyricsEditTarget in
            guard let lyrics = lyricsPlayback.currentLyrics else {
                return .noLyrics
            }
            guard selectedPlayer.currentTrack?.id == track.id else {
                return .unavailable
            }

            // The mark has to be in the file before the editor gets it: the
            // saving is done by the user in another app from here on, and
            // LyricsX never sees the result to mark it afterwards.
            //
            // Only when the write lands on the file about to be opened, though.
            // Lyrics that came from beside the track are read-only by default,
            // so persisting them produces a library copy — and the user would
            // then be editing a file the lookup never reaches, since the
            // beside-track original still wins. Those files are not the switch's
            // business anyway, so leaving them unmarked costs nothing.
            if let localURL = lyrics.metadata.localURL {
                if settingsSnapshot.lyricsPersistRewritesFileInPlace(localURL) {
                    lyrics.markAsUserPicked(origin: .edit)
                    lyrics.metadata.needsPersist = true
                    lyrics.persist()
                }
            } else if lyrics.metadata.needsPersist {
                // Never written anywhere yet, so this creates the library file
                // and the mark rides along with it.
                lyrics.markAsUserPicked(origin: .edit)
                lyrics.persist()
            }
            guard let localURL = lyrics.metadata.localURL else {
                return .unavailable
            }
            // Opening should work for every local lyrics file, including user-owned
            // beside-track files. Only the custom lyrics library needs a security scope.
            return .file(
                localURL,
                settingsSnapshot.lyricsSecurityScopedDirectory(containing: localURL)
            )
        }

        let url: URL
        let securityScopedDirectoryURL: URL?
        switch existingLyricsTarget {
        case .file(let localURL, let scopedDirectoryURL):
            url = localURL
            securityScopedDirectoryURL = scopedDirectoryURL
        case .unavailable:
            return
        case .noLyrics:
            guard let destination = settingsSnapshot.lyricsSavingDestination(
                title: track.title,
                artist: track.artist
            ) else {
                NSSound.beep()
                return
            }
            do {
                // The new file opens with the mark already on its first line,
                // so lyrics typed underneath count as the user's own choice.
                url = try LyricsStoragePolicy.prepareEmptyFile(
                    at: destination,
                    initialContents: Lyrics.userPickMarkLine(origin: .edit)
                )
                securityScopedDirectoryURL = destination.securityScopedDirectoryURL
            } catch {
                log(error.localizedDescription)
                NSSound.beep()
                return
            }
        }

        let workspace = NSWorkspace.shared
        if let securityScopedDirectoryURL,
           !securityScopedDirectoryURL.startAccessingSecurityScopedResource() {
            NSSound.beep()
            return
        }
        guard let textEditURL = workspace.urlForApplication(withBundleIdentifier: "com.apple.TextEdit") else {
            securityScopedDirectoryURL?.stopAccessingSecurityScopedResource()
            NSSound.beep()
            return
        }
        workspace.open([url], withApplicationAt: textEditURL, configuration: .init()) { _, error in
            securityScopedDirectoryURL?.stopAccessingSecurityScopedResource()
            if error != nil {
                DispatchQueue.main.async {
                    NSSound.beep()
                }
            }
        }
    }

    @IBAction func nextLyricsCandidate(_ sender: Any?) {
        lyricsPlayback.advanceToNextLyricsCandidate()
    }

    /// The switch itself reports back asynchronously — the replenish path has to
    /// finish a search first — so both paths are answered from one subscription
    /// rather than from the action's return value.
    private func observeLyricsCandidateSwitches() {
        lyricsCandidateSwitchCancellable = lyricsPlayback.candidateSwitchOutcomes
            .receive(on: DispatchQueue.main)
            .sink { outcome in
                Task { @MainActor in
                    guard let message = AppDelegate.message(for: outcome) else {
                        NSSound.beep()
                        return
                    }
                    TransientMessageWindowController.shared.present(message: message)
                }
            }
    }

    private static func message(for outcome: LyricsCandidateSwitchOutcome) -> String? {
        switch outcome {
        case .switched(let position, let total, let service):
            guard let service, !service.isEmpty else {
                let format = NSLocalizedString("Lyrics %1$d of %2$d", comment: "Transient message after switching to another lyrics candidate, when the source is unknown. %1$d is the 1-based position, %2$d the number of candidates.")
                return String(format: format, position, total)
            }
            let format = NSLocalizedString("Lyrics %1$d of %2$d · %3$@", comment: "Transient message after switching to another lyrics candidate. %1$d is the 1-based position, %2$d the number of candidates, %3$@ the lyrics source name.")
            return String(format: format, position, total, service)
        case .searching:
            return NSLocalizedString("Searching for other lyrics…", comment: "Transient message shown when the next-candidate shortcut has to run a search first, because nothing else was in the pool.")
        case .exhausted:
            return NSLocalizedString("No other lyrics found", comment: "Transient message shown when a search for other lyrics candidates turned up nothing but what is already displayed.")
        case .unavailable:
            return nil
        }
    }

    @IBAction func wrongLyrics(_ sender: Any?) {
        guard let track = selectedPlayer.currentTrack else {
            return
        }
        defaults[.noSearchingTrackIds].append(track.id)
        if settingsSnapshot.current.lab.writeToiTunesAutomatically {
            lyricsPlayback.removeRejectedLyricsFromMusic(of: track)
        }
        removeRejectedLyricsFile()
        lyricsPlayback.currentLyrics = nil
        lyricsPlayback.cancelLyricsSearches()
    }

    @IBAction func doNotSearchLyricsForThisAlbum(_ sender: Any?) {
        guard let track = selectedPlayer.currentTrack,
              let album = track.album else {
            return
        }
        defaults[.noSearchingAlbumNames].append(album)
        if settingsSnapshot.current.lab.writeToiTunesAutomatically {
            lyricsPlayback.removeRejectedLyricsFromMusic(of: track)
        }
        removeRejectedLyricsFile()
        lyricsPlayback.currentLyrics = nil
        lyricsPlayback.cancelLyricsSearches()
    }

    /// Deletes LyricsX's own copy of the lyrics the user just rejected, so the
    /// next lookup cannot bring them back. A file beside the track is left
    /// alone: it is the user's, not LyricsX's to delete.
    private func removeRejectedLyricsFile() {
        guard let fileURL = LyricsStoragePolicy.fileToRemoveWhenRejected(
            localURL: lyricsPlayback.currentLyrics?.metadata.localURL,
            defaultDirectoryURL: settingsSnapshot.lyricsDefaultSavingDirectory,
            customDirectoryURL: settingsSnapshot.lyricsCustomSavingPath
        ) else {
            return
        }
        try? FileManager.default.removeItem(at: fileURL)
    }

    /// Registers the defaults of the keys that stay in `UserDefaults`. The
    /// preferences in `Settings` carry their defaults on their fields.
    func registerUserDefaults() {
        let defaultsUrl = Bundle.main.url(forResource: "UserDefaults", withExtension: "plist")!
        if let dict = NSDictionary(contentsOf: defaultsUrl) as? [String: Any] {
            defaults.register(defaults: dict)
        }
        defaults.register(defaults: [
            .desktopLyricsXPositionFactor: 0.5,
            .desktopLyricsYPositionFactor: 0.9,
        ])
    }
}

extension AppDelegate: SPUStandardUserDriverDelegate {
    func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool) -> Bool {
        return true
    }
}

extension AppDelegate: SPUUpdaterDelegate {
    // Sparkle's channel contract: items WITHOUT <sparkle:channel> are always
    // eligible; items WITH a channel are only eligible if the channel name is
    // in the returned set. So {} = "stable only", {"beta"} = "stable + beta".
    func allowedChannels(for updater: SPUUpdater) -> Set<String> {
        return settingsSnapshot.current.general.receiveBetaUpdates ? ["beta"] : []
    }
}

/// The tags `Main.storyboard` gives the status menu's switch items.
private enum StatusMenuItemTag {
    static let menuBarLyricsEnabled = 100
    static let desktopLyricsEnabled = 101
}
