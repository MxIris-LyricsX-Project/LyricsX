import AppKit
import Combine
import FoundationToolbox
import LyricsXSettings
import SwiftUI
import UIFoundationSettingsUI

/// Binds a settings page to a branch or a field of the settings model:
/// `@Setting(\.desktopLyrics) var desktopLyrics`.
///
/// Spelled with the module name because SwiftUI has a `Settings` of its own.
typealias Setting<Value> = AppSettings<LyricsXSettings.Settings, Value>

/// The settings window: a sidebar of pages beside the selected page.
///
/// `AppDelegate` holds the only one, and opens it from the status menu, the
/// global shortcut and the Dock.
@Loggable(subsystem: "com.JH.LyricsX.diagnostics", category: "SettingsWindow")
final class LyricsXSettingsWindowController: SettingsWindowController {
    /// Posted, with the controller as its object, when the settings window is
    /// about to close, once editing in it has ended. Pages hear it through
    /// `onSettingsWindowClose(perform:)`.
    static let willCloseNotification = Notification.Name("LyricsXSettingsWindowWillClose")

    /// The pages in the sidebar, in order.
    let pageIdentifiers: [SettingsPageIdentifier]

    private var windowCloseObservation: AnyCancellable?

    init(navigator: SettingsNavigator? = nil) {
        let pages = Self.makePages()
        pageIdentifiers = pages.map(\.identifier)
        super.init(configuration: Self.configuration, navigator: navigator) {
            pages.map(\.page)
        }
    }

    /// The sidebar's pages in `SettingsPageIdentifier` order.
    private static func makePages() -> [(identifier: SettingsPageIdentifier, page: SettingsPage)] {
        SettingsPageIdentifier.allCases.map { identifier in
            switch identifier {
            case .general:
                (identifier, GeneralSettingsPage.settingsPage)
            case .desktopLyrics:
                (identifier, DesktopLyricsSettingsPage.settingsPage)
            case .lyricsWindow:
                (identifier, LyricsWindowSettingsPage.settingsPage)
            case .menuBar:
                (identifier, MenuBarSettingsPage.settingsPage)
            case .shortcuts:
                (identifier, ShortcutSettingsPage.settingsPage)
            case .lyricsSources:
                (identifier, LyricsSourcesSettingsPage.settingsPage)
            case .filter:
                (identifier, FilterSettingsPage.settingsPage)
            case .translation:
                (identifier, TranslationSettingsPage.settingsPage)
            case .appleMusic:
                (identifier, AppleMusicSettingsPage.settingsPage)
            case .lab:
                (identifier, LabSettingsPage.settingsPage)
            }
        }
    }

    private static var configuration: SettingsConfiguration {
        SettingsConfiguration(
            title: NSLocalizedString("Settings", comment: "Title of the settings window."),
            // The 185 pt sidebar beside a 635 pt page: all ten pages were
            // checked at this width and lay out without crowding (proposal
            // 0006, checkpoint C1), so it stays.
            contentWidth: 820,
            // The tallest page of fixed length, Shortcuts, needs 449 pt for
            // its ten recorders (a 409 pt section and the form's 20 pt insets
            // above and below); Filter needs 427 pt. Both open without
            // scrolling; the longer pages scroll.
            minimumContentHeight: 450
        )
    }

    override func windowDidLoad() {
        super.windowDidLoad()
        windowCloseObservation = NotificationCenter.default.publisher(for: NSWindow.willCloseNotification, object: contentWindow)
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.windowWillClose()
                }
            }
    }

    /// Closing the window only orders it out: the pages stay, so a text field
    /// being edited neither loses focus nor disappears, and would keep its
    /// text unstored. So editing ends first — which also hands an input
    /// method's unfinished composition to the field's binding — and then the
    /// pages are told, and store what their fields hold.
    private func windowWillClose() {
        contentWindow.makeFirstResponder(nil)
        NotificationCenter.default.post(name: Self.willCloseNotification, object: self)
    }

    /// Brings the app forward with the window. LyricsX lives in the menu bar
    /// and is never the active app when the window is asked for, so without
    /// this the window opens behind whatever app the user is in.
    override func showWindow(_ sender: Any?) {
        super.showWindow(sender)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Opens the window on `page`, or on the page it was last on when the
    /// sidebar has no such page.
    func show(page: SettingsPageIdentifier) {
        if pageIdentifiers.contains(page) {
            navigator.navigate(to: page.rawValue)
        } else {
            #log(.error, "The settings window has no page \(page.rawValue, privacy: .public)")
        }
        showWindow(nil)
    }
}

extension View {
    /// Runs `action` when the settings window is about to close, while it
    /// closes.
    ///
    /// Closing the window only orders it out and keeps its pages, so a page's
    /// `onDisappear` does not run then; a page whose text fields store when
    /// editing ends passes the same function to both. `action` runs from the
    /// notification's observer, not on a later update of the view, which a
    /// window that is no longer on screen might not get.
    func onSettingsWindowClose(perform action: @escaping @MainActor () -> Void) -> some View {
        modifier(SettingsWindowCloseAction(action: action))
    }
}

private struct SettingsWindowCloseAction: ViewModifier {
    let action: @MainActor () -> Void

    @State
    private var observation = SettingsWindowCloseObservation()

    func body(content: Content) -> some View {
        content
            .onAppear { observation.start(action) }
            .onDisappear { observation.stop() }
    }
}

/// Holds the subscription to `LyricsXSettingsWindowController.willCloseNotification`
/// while the page is on screen.
@MainActor
private final class SettingsWindowCloseObservation {
    private var subscription: AnyCancellable?

    func start(_ action: @escaping @MainActor () -> Void) {
        subscription = NotificationCenter.default.publisher(for: LyricsXSettingsWindowController.willCloseNotification)
            .sink { _ in
                MainActor.assumeIsolated {
                    action()
                }
            }
    }

    func stop() {
        subscription = nil
    }
}
