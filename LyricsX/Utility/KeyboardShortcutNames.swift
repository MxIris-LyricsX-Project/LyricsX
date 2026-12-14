import KeyboardShortcuts

/// The global shortcuts set on the Shortcuts preference pane.
///
/// KeyboardShortcuts stores each one in `UserDefaults.standard` under
/// `KeyboardShortcuts_<rawValue>`. The raw values deliberately differ from the
/// `Shortcut…` keys MASShortcut wrote: those archives are left where they are,
/// unread, so a downgraded build still finds the shortcuts it knew.
extension KeyboardShortcuts.Name {
    static let toggleMenuBarLyrics = Self("ToggleMenuBarLyrics")
    static let toggleKaraokeLyrics = Self("ToggleKaraokeLyrics")
    static let showLyricsWindow = Self("ShowLyricsWindow")
    static let increaseOffset = Self("IncreaseOffset")
    static let decreaseOffset = Self("DecreaseOffset")
    static let writeToiTunes = Self("WriteToiTunes")
    static let searchLyrics = Self("SearchLyrics")
    static let wrongLyrics = Self("WrongLyrics")
    static let nextLyricsCandidate = Self("NextLyricsCandidate")
    static let togglePreferences = Self("TogglePreferences")
}
