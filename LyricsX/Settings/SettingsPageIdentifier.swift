/// The pages of the settings window, in sidebar order.
///
/// Each raw value is the page's `SettingsPage` identifier, which stays the
/// same in every language, and the value the Debug-only
/// `-LyricsXOpenSettingsPage` launch argument names.
enum SettingsPageIdentifier: String, CaseIterable {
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
