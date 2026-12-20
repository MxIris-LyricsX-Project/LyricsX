/// The pages of the settings window's sidebar style, in sidebar order.
///
/// Each raw value is the page's `SettingsPage` identifier, which stays the
/// same in every language, and a value the Debug-only
/// `-LyricsXOpenSettingsPage` launch argument names.
public enum SettingsPageIdentifier: String, CaseIterable, Sendable {
    case general
    case desktopLyrics
    case lyricsWindow
    case menuBar
    case shortcuts
    case lyricsSources
    case filter
    case translation
    case appleMusic
    case lab
}

/// The panes of the settings window's classic toolbar style: the old
/// window's six tabs, in its toolbar order.
///
/// Each raw value is the pane's `SettingsPage` identifier, and a value the
/// Debug-only `-LyricsXOpenSettingsPage` launch argument names too.
public enum ClassicSettingsPaneIdentifier: String, CaseIterable, Sendable {
    case general
    case display
    case shortcut
    case filter
    case lab
    case source
}
