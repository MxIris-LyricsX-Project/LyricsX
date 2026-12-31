import AppKit
import LyricsAppCore
import LyricsAppleMusicUI
import LyricsFoundation
import UIFoundation

/// When LyricsX is an ordinary app: while the lyrics panel, the settings window
/// or the Search Lyrics panel is open, it has a Dock icon and a menu bar and is
/// in the ⌘Tab switcher; otherwise it lives in the menu bar alone.
///
/// `WindowLifecycleController` follows the windows and asks here which of them
/// count, and what to show when there is none. See
/// `Documentations/Internal/WindowsAndDockIcon.md`.
@MainActor
extension AppDelegate {
    /// Set by LyricsXHelper on the command line when it opens the app because
    /// the player was opened. Must match `launchedByHelperArgument` there.
    private static let launchedByHelperKey = "LyricsXLaunchedByHelper"

    func applicationWillFinishLaunching(_ notification: Notification) {
        windowLifecycleController.delegate = self
        windowLifecycleController.automaticallyUpdatesActivationPolicy = true
        // The system opens the ordinary apps that were running again when the
        // user logs in, windows and all. LyricsX, one while the panel is open,
        // comes back at login only when the user asked for it in the settings.
        NSApp.disableRelaunchOnLogin()
        // Nothing here opens in tabs, and the Window menu would offer them.
        NSWindow.allowsAutomaticWindowTabbing = false
    }

    /// The app was opened while it is running: from the Finder, Spotlight, the
    /// Dock, or with a click on the desktop widget.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        windowLifecycleController.handleReopen()
    }

    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool {
        windowLifecycleController.shouldOpenUntitledDocument()
    }
}

@MainActor
extension AppDelegate: WindowLifecycleController.Delegate {
    /// Told by the window's controller, not by comparing with the windows the
    /// app delegate has: asking for those would build the ones that nobody
    /// opened yet. A window that is not listed gives LyricsX no Dock icon,
    /// which is right for the desktop lyrics, messages and Sparkle's windows.
    func windowLifecycleController(
        _ controller: WindowLifecycleController,
        isPrimaryWindow window: NSWindow
    ) -> Bool {
        switch window.windowController {
        case is AppleMusicLyrics.WindowController,
             is LyricsHUDWindowController,
             is LyricsXSettingsWindowController,
             is SearchLyricsWindowController:
            true
        default:
            false
        }
    }

    func windowLifecycleController(
        _ controller: WindowLifecycleController,
        presentationFor reason: WindowLifecycleController.PresentationReason
    ) -> WindowLifecycleController.Presentation {
        // AppKit asks before `applicationDidFinishLaunching(_:)`, which reads
        // the settings and sets up what the windows show. It resumes this.
        guard isReadyToShowWindows else { return .later }

        switch reason {
        case .launch:
            return presentationAtLaunch()
        case .reopen:
            return .window(settingsWindowController)
        case .lastDocumentClosed:
            return .nothing
        }
    }

    private func presentationAtLaunch() -> WindowLifecycleController.Presentation {
        let restoration = LyricsPanelRestoration(
            wasPanelOpen: defaults[.isShowLyricsHUD],
            isLaunchedByHelper: UserDefaults.standard.bool(forKey: Self.launchedByHelperKey)
        )
        switch restoration {
        case .restore:
            return .custom { [weak self] in
                self?.openLyricsHUD()
            }
        case .restoreInBackground:
            // Once this is answered with nothing, the controller no longer
            // brings the app to the front for the windows it shows. It still
            // asks to be active as it adds the Dock icon to a window that is on
            // the screen, and the system grants that to a window under the
            // pointer. So the icon comes first, and nothing is asked for.
            DispatchQueue.main.async { [weak self] in
                NSApp.setActivationPolicy(.regular)
                self?.openLyricsHUD()
            }
            return .nothing
        case .none:
            return .nothing
        }
    }
}
