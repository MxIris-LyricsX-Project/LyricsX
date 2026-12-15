import Testing
import LyricsXSettings

// One key combination recorded for two actions fires both (left over from
// the shortcut library swap, proposal 0005). The Shortcuts page refuses a
// recording that another action already holds. The rule is generic so this
// module does not depend on KeyboardShortcuts; plain strings stand in for its
// names and shortcuts here.

private let shortcutNames = ["toggleMenuBarLyrics", "toggleKaraokeLyrics", "showLyricsWindow", "searchLyrics"]

private func conflictingName(
    for shortcut: String,
    recordingName: String,
    shortcutsByName: [String: String]
) -> String? {
    ShortcutConflictPolicy.conflictingName(
        for: shortcut,
        recordingName: recordingName,
        among: shortcutNames,
        shortcutForName: { shortcutsByName[$0] }
    )
}

@Test
func aShortcutHeldByAnotherNameConflicts() {
    let shortcutsByName = ["toggleMenuBarLyrics": "⌥⌘M", "showLyricsWindow": "⌥⌘L"]

    #expect(conflictingName(for: "⌥⌘L", recordingName: "searchLyrics", shortcutsByName: shortcutsByName) == "showLyricsWindow")
}

@Test
func recordingTheShortcutANameAlreadyHoldsIsNoConflict() {
    let shortcutsByName = ["showLyricsWindow": "⌥⌘L"]

    #expect(conflictingName(for: "⌥⌘L", recordingName: "showLyricsWindow", shortcutsByName: shortcutsByName) == nil)
}

@Test
func aShortcutNobodyHoldsIsNoConflict() {
    let shortcutsByName = ["toggleMenuBarLyrics": "⌥⌘M"]

    #expect(conflictingName(for: "⌥⌘K", recordingName: "searchLyrics", shortcutsByName: shortcutsByName) == nil)
}

/// Shortcuts recorded before the page refused duplicates can still be held
/// twice; the page names the first of them in its own order, every time.
@Test
func withTwoHoldersTheFirstInPageOrderIsNamed() {
    let shortcutsByName = ["toggleKaraokeLyrics": "⌥⌘K", "searchLyrics": "⌥⌘K"]

    #expect(conflictingName(for: "⌥⌘K", recordingName: "toggleMenuBarLyrics", shortcutsByName: shortcutsByName) == "toggleKaraokeLyrics")
    #expect(conflictingName(for: "⌥⌘K", recordingName: "toggleKaraokeLyrics", shortcutsByName: shortcutsByName) == "searchLyrics")
}
