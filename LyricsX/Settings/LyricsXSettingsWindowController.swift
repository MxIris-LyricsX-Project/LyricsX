import AppKit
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
    /// The pages in the sidebar, in order.
    let pageIdentifiers: [SettingsPageIdentifier]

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
