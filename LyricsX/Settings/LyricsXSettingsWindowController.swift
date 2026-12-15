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

    /// The sidebar's pages in `SettingsPageIdentifier` order: the SwiftUI
    /// pages written so far, and the old panes standing in for the others.
    private static func makePages() -> [(identifier: SettingsPageIdentifier, page: SettingsPage)] {
        let legacyPanes = Dictionary(
            uniqueKeysWithValues: LegacyPreferencePane.Pane.allCases.map { legacyPane in
                (legacyPane.pageIdentifier, legacyPane)
            }
        )
        return SettingsPageIdentifier.allCases.compactMap { identifier in
            switch identifier {
            case .general:
                (identifier, GeneralSettingsPage.settingsPage)
            case .desktopLyrics:
                (identifier, DesktopLyricsSettingsPage.settingsPage)
            case .lyricsWindow:
                (identifier, LyricsWindowSettingsPage.settingsPage)
            case .filter:
                (identifier, FilterSettingsPage.settingsPage)
            case .shortcuts:
                (identifier, ShortcutSettingsPage.settingsPage)
            case .lyricsSources:
                (identifier, LyricsSourcesSettingsPage.settingsPage)
            case .menuBar:
                (identifier, MenuBarSettingsPage.settingsPage)
            case .lab:
                (identifier, LabSettingsPage.settingsPage)
            default:
                legacyPanes[identifier].map { legacyPane in (identifier, legacyPane.settingsPage) }
            }
        }
    }

    private static var configuration: SettingsConfiguration {
        SettingsConfiguration(
            title: NSLocalizedString("Settings", comment: "Title of the settings window."),
            // Wide enough for the old preferences panes, the widest of which
            // is 615 pt, beside the 185 pt sidebar. Revisit once SwiftUI pages
            // have replaced them all.
            contentWidth: 820
        )
    }

    /// Brings the app forward with the window. LyricsX lives in the menu bar
    /// and is never the active app when the window is asked for, so without
    /// this the window opens behind whatever app the user is in.
    override func showWindow(_ sender: Any?) {
        super.showWindow(sender)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Presents one of the old AppKit sheets over the settings window, from a
    /// SwiftUI page that has no view controller of its own to present it.
    /// Does nothing while the window shows a sheet already, or is not open.
    ///
    /// Only until step 10 of proposal 0006 rewrites the sheets in SwiftUI,
    /// which the pages show with `.sheet`.
    static func presentLegacySheet(_ viewController: NSViewController) {
        guard let settingsWindow = NSApp.windows.first(where: { $0 is SettingsWindow }),
              settingsWindow.attachedSheet == nil,
              let contentViewController = settingsWindow.contentViewController else {
            return
        }
        contentViewController.presentAsSheet(viewController)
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
