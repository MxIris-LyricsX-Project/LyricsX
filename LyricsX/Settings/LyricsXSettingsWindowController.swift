import AppKit
import Combine
import LyricsSettings
import SwiftUI
import UIFoundationSettingsUI

/// Binds a settings page to a branch or a field of the settings model:
/// `@Setting(\.desktopLyrics) var desktopLyrics`.
///
/// Spelled with the module name because SwiftUI has a `Settings` of its own.
typealias Setting<Value> = AppSettings<LyricsSettings.Settings, Value>

/// The settings window, in either of its styles: a sidebar of ten pages
/// beside the selected page, or the old window's six panes as toolbar tabs.
///
/// `AppDelegate` holds the only one, and opens it from the status menu, the
/// global shortcut and the Dock. The style is read once, here: when the
/// setting changes, `AppDelegate` replaces the controller with one in the new
/// style.
final class LyricsXSettingsWindowController: SettingsWindowController {
    /// Posted, with the controller as its object, when the settings window is
    /// about to close, once editing in it has ended. Pages hear it through
    /// `onSettingsWindowClose(perform:)`, which passes on only the
    /// notifications of the window the page is in.
    static let willCloseNotification = Notification.Name("LyricsXSettingsWindowWillClose")

    /// Posted, with the controller as its object, when the window is shown
    /// again after it was closed. Pages hear it through
    /// `onSettingsWindowReopen(perform:)`.
    static let didReopenNotification = Notification.Name("LyricsXSettingsWindowDidReopen")

    /// The style the window was built in.
    let style: SettingsWindowStyle

    private var windowCloseObservation: AnyCancellable?

    /// Whether the window has closed since it was last shown.
    private var isWindowClosed = false

    init(style: SettingsWindowStyle, navigator: SettingsNavigator? = nil) {
        self.style = style
        let pages = switch style {
        case .sidebar:
            Self.makeSidebarPages()
        case .toolbar:
            Self.makeClassicPanes()
        }
        super.init(configuration: Self.configuration(for: style), navigator: navigator) {
            pages
        }
    }

    /// The sidebar's pages in `SettingsPageIdentifier` order.
    private static func makeSidebarPages() -> [SettingsPage] {
        SettingsPageIdentifier.allCases.map { identifier in
            switch identifier {
            case .general:
                GeneralSettingsPage.settingsPage
            case .desktopLyrics:
                DesktopLyricsSettingsPage.settingsPage
            case .lyricsWindow:
                LyricsWindowSettingsPage.settingsPage
            case .menuBar:
                MenuBarSettingsPage.settingsPage
            case .shortcuts:
                ShortcutSettingsPage.settingsPage
            case .lyricsSources:
                LyricsSourcesSettingsPage.settingsPage
            case .filter:
                FilterSettingsPage.settingsPage
            case .translation:
                TranslationSettingsPage.settingsPage
            case .appleMusic:
                AppleMusicSettingsPage.settingsPage
            case .lab:
                LabSettingsPage.settingsPage
            }
        }
    }

    /// The classic style's panes in `ClassicSettingsPaneIdentifier` order,
    /// the old window's toolbar order.
    private static func makeClassicPanes() -> [SettingsPage] {
        ClassicSettingsPaneIdentifier.allCases.map { identifier in
            switch identifier {
            case .general:
                ClassicGeneralSettingsPane.settingsPage
            case .display:
                ClassicDisplaySettingsPane.settingsPage
            case .shortcut:
                ClassicShortcutSettingsPane.settingsPage
            case .filter:
                ClassicFilterSettingsPane.settingsPage
            case .lab:
                ClassicLabSettingsPane.settingsPage
            case .source:
                ClassicSourceSettingsPane.settingsPage
            }
        }
    }

    private static func configuration(for style: SettingsWindowStyle) -> SettingsConfiguration {
        let title = NSLocalizedString("Settings", comment: "Title of the settings window.")
        switch style {
        case .sidebar:
            return SettingsConfiguration(
                title: title,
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
        case .toolbar:
            return SettingsConfiguration(
                title: title,
                style: .toolbar,
                // A pane is `contentWidth` less the 185 pt sidebar UIFoundation
                // still counts in this style: 615 pt, the old window's widest
                // pane, Lab. Each pane sets the window's height.
                contentWidth: 800
            )
        }
    }

    override func windowDidLoad() {
        super.windowDidLoad()
        // A state left to restore keeps AppKit from asking what to show at the
        // next launch, and the lyrics panel would not come back.
        contentWindow.isRestorable = false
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
        isWindowClosed = true
    }

    /// Brings the app forward with the window. Unless another of its windows is
    /// in front, LyricsX is not the active app when the window is asked for, so
    /// without this the window opens behind whatever app the user is in.
    ///
    /// A window shown again after it closed comes back with its pages as
    /// they were, so the page on screen does not appear again; the pages are
    /// told instead, once the window is shown.
    override func showWindow(_ sender: Any?) {
        super.showWindow(sender)
        NSApp.activate(ignoringOtherApps: true)
        if isWindowClosed {
            isWindowClosed = false
            NotificationCenter.default.post(name: Self.didReopenNotification, object: self)
        }
    }

    /// What the global shortcut does: closes the window while it is on
    /// screen, and shows it otherwise — but brings it forward rather than
    /// closing it while a sheet is open on it, as `SettingsWindowToggle`
    /// says, since closing it then would lose what is typed in the sheet.
    func toggle() {
        switch SettingsWindowToggle.action(
            isWindowVisible: window?.isVisible ?? false,
            hasAttachedSheet: window?.attachedSheet != nil
        ) {
        case .close:
            close()
        case .show:
            showWindow(nil)
        }
    }

    /// Opens the window on `page`, or, in the classic style, on the pane
    /// holding the page's settings.
    func show(page: SettingsPageIdentifier) {
        switch style {
        case .sidebar:
            navigator.navigate(to: page.rawValue)
        case .toolbar:
            navigator.navigate(to: SettingsWindowPageMapping.classicPane(holding: page).rawValue)
        }
        showWindow(nil)
    }

    /// The page on screen, or the one the window shows when it opens; in the
    /// classic style, the sidebar page the pane on screen leads back to. A
    /// window built in the other style opens on it through `show(page:)`.
    var currentPage: SettingsPageIdentifier {
        switch style {
        case .sidebar:
            navigator.currentPageID.flatMap(SettingsPageIdentifier.init(rawValue:)) ?? .general
        case .toolbar:
            navigator.currentPageID
                .flatMap(ClassicSettingsPaneIdentifier.init(rawValue:))
                .map(SettingsWindowPageMapping.sidebarPage(for:)) ?? .general
        }
    }
}

extension View {
    /// Runs `action` when the settings window this view is in is about to
    /// close, while it closes.
    ///
    /// Closing the window only orders it out and keeps its pages, so a page's
    /// `onDisappear` does not run then; a page whose text fields store when
    /// editing ends passes the same function to both. `action` runs from the
    /// notification's observer, not on a later update of the view, which a
    /// window that is no longer on screen might not get.
    ///
    /// Only this view's own window counts: switching styles builds a second
    /// window, and a page of the old one must not store what it shows when
    /// the new one closes.
    func onSettingsWindowClose(perform action: @escaping @MainActor () -> Void) -> some View {
        modifier(SettingsWindowNotificationAction(name: LyricsXSettingsWindowController.willCloseNotification, action: action))
    }

    /// Runs `action` when the settings window this view is in is shown again
    /// after it was closed, with this page still in it.
    ///
    /// The window keeps its pages while it is closed, so the page on screen
    /// does not appear again when the window comes back, and its `onAppear`
    /// does not run; a page that checks something each time it comes on
    /// screen passes the same work to both.
    func onSettingsWindowReopen(perform action: @escaping @MainActor () -> Void) -> some View {
        modifier(SettingsWindowNotificationAction(name: LyricsXSettingsWindowController.didReopenNotification, action: action))
    }
}

private struct SettingsWindowNotificationAction: ViewModifier {
    let name: Notification.Name

    let action: @MainActor () -> Void

    @State
    private var observation = SettingsWindowNotificationObservation()

    func body(content: Content) -> some View {
        content
            .background(SettingsWindowAnchor(observation: observation))
            .onAppear { observation.start(name: name, action: action) }
            .onDisappear { observation.stop() }
    }
}

/// An empty view behind the page, whose window is the window the page is in.
///
/// The page can appear before its hosting view is in a window, so the
/// observation keeps the view, not the window, and asks it for its window
/// when a notification comes in.
private struct SettingsWindowAnchor: NSViewRepresentable {
    let observation: SettingsWindowNotificationObservation

    func makeNSView(context: Context) -> SettingsWindowAnchorView {
        let anchorView = SettingsWindowAnchorView()
        observation.anchorView = anchorView
        return anchorView
    }

    func updateNSView(_ anchorView: SettingsWindowAnchorView, context: Context) {
        observation.anchorView = anchorView
    }
}

/// Takes no clicks, so nothing behind the page's controls changes how they
/// are reached.
private final class SettingsWindowAnchorView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }
}

/// Holds the subscription to one of `LyricsXSettingsWindowController`'s
/// notifications while the page is on screen, and passes on only those of
/// the controller whose window the page is in.
@MainActor
private final class SettingsWindowNotificationObservation {
    /// The view behind the page; its window is the page's.
    weak var anchorView: NSView?

    private var subscription: AnyCancellable?

    func start(name: Notification.Name, action: @escaping @MainActor () -> Void) {
        subscription = NotificationCenter.default.publisher(for: name)
            .sink { [weak self] notification in
                MainActor.assumeIsolated {
                    guard let self, self.isPostedForPageWindow(notification) else {
                        return
                    }
                    action()
                }
            }
    }

    func stop() {
        subscription = nil
    }

    /// Whether `notification` comes from the controller of the window the
    /// page is in. A page not in a window yet hears nothing.
    private func isPostedForPageWindow(_ notification: Notification) -> Bool {
        guard let pageWindow = anchorView?.window,
              let windowController = notification.object as? NSWindowController
        else {
            return false
        }
        return windowController.window === pageWindow
    }
}
