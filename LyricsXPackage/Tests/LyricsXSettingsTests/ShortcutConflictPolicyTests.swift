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

// The page refuses a recording by naming the action that already holds the
// combination, in the words of the label beside that action's recorder.

private let recorderLabels = [
    (name: "toggleMenuBarLyrics", label: "Show / Hide menu bar lyrics:"),
    (name: "toggleKaraokeLyrics", label: "顯示 / 隱藏卡拉OK歌詞："),
    (name: "showLyricsWindow", label: "標記歌詞錯誤"),
    (name: "searchLyrics", label: "Search lyrics :"),
]

private func refusedActionTitle(for shortcut: String, recordingName: String, shortcutsByName: [String: String]) -> String? {
    ShortcutConflictPolicy.conflictingActionTitle(
        for: shortcut,
        recordingName: recordingName,
        among: recorderLabels,
        shortcutForName: { shortcutsByName[$0] }
    )
}

@Test
func recordingAShortcutHeldByAnotherActionIsRefused() {
    let shortcutsByName = ["toggleMenuBarLyrics": "⌥⌘M", "toggleKaraokeLyrics": "⌥⌘K"]

    #expect(refusedActionTitle(for: "⌥⌘M", recordingName: "searchLyrics", shortcutsByName: shortcutsByName) == "Show / Hide menu bar lyrics")
    #expect(refusedActionTitle(for: "⌥⌘M", recordingName: "toggleMenuBarLyrics", shortcutsByName: shortcutsByName) == nil)
    #expect(refusedActionTitle(for: "⌥⌘L", recordingName: "searchLyrics", shortcutsByName: shortcutsByName) == nil)
}

/// The labels end in a colon in some languages and not in others, ASCII or
/// full-width; the refusal quotes the action without it.
@Test
func theRefusalQuotesTheLabelWithoutItsColon() {
    let shortcutsByName = ["toggleKaraokeLyrics": "⌥⌘K", "showLyricsWindow": "⌥⌘L", "searchLyrics": "⌥⌘S"]

    #expect(refusedActionTitle(for: "⌥⌘K", recordingName: "searchLyrics", shortcutsByName: shortcutsByName) == "顯示 / 隱藏卡拉OK歌詞")
    #expect(refusedActionTitle(for: "⌥⌘L", recordingName: "searchLyrics", shortcutsByName: shortcutsByName) == "標記歌詞錯誤")
    #expect(refusedActionTitle(for: "⌥⌘S", recordingName: "showLyricsWindow", shortcutsByName: shortcutsByName) == "Search lyrics")
}
