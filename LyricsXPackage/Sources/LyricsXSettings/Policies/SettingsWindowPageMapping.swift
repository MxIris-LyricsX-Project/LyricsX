/// Which page of one window style holds the settings a page of the other
/// style shows, so that switching styles, or opening the window on a page of
/// the style it is not in, lands where the same settings are.
///
/// The classic style keeps the old window's six panes: Display holds what the
/// Desktop Lyrics and Lyrics Window pages hold, and Lab what the Menu Bar,
/// Translation, Apple Music and Lab pages hold.
public enum SettingsWindowPageMapping {
    /// The classic pane that holds the page's settings.
    public static func classicPane(holding page: SettingsPageIdentifier) -> ClassicSettingsPaneIdentifier {
        switch page {
        case .general:
            .general
        case .desktopLyrics, .lyricsWindow:
            .display
        case .shortcuts:
            .shortcut
        case .lyricsSources:
            .source
        case .filter:
            .filter
        case .menuBar, .translation, .appleMusic, .lab:
            .lab
        }
    }

    /// The sidebar page a classic pane opens on when the style switches back:
    /// the page named after it — Lab opens the Lab page, although it also
    /// holds the Menu Bar, Translation and Apple Music settings — or, for
    /// Display, the first of the two pages it was split into.
    public static func sidebarPage(for pane: ClassicSettingsPaneIdentifier) -> SettingsPageIdentifier {
        switch pane {
        case .general:
            .general
        case .display:
            .desktopLyrics
        case .shortcut:
            .shortcuts
        case .filter:
            .filter
        case .lab:
            .lab
        case .source:
            .lyricsSources
        }
    }

    /// The page an identifier of either style names — a classic pane as the
    /// sidebar page it leads back to — or `nil` when it names none. The
    /// window shows the page in its own style through ``classicPane(holding:)``,
    /// which takes a classic pane's page back to that pane.
    public static func page(named identifier: String) -> SettingsPageIdentifier? {
        if let page = SettingsPageIdentifier(rawValue: identifier) {
            return page
        }
        return ClassicSettingsPaneIdentifier(rawValue: identifier).map(sidebarPage(for:))
    }
}
