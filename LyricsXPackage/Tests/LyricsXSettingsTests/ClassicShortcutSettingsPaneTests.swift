import Foundation
import Testing

// The classic Shortcut pane lays the ten global shortcuts out as the old
// window's Shortcut pane did: one grid, a right-aligned label column 300 pt
// wide beside a 250 pt column of recorders. The actions, their order and
// their labels come from the table the sidebar page lays out too, and every
// recorder is the shared one that refuses a combination another action holds.
// The pane and its controls are in the app target, so this reads their
// sources; how the pane looks is checked against the old window's inventory.

private func source(of relativePath: String) throws -> String {
    try ApplicationSource.text(of: relativePath)
}

private let classicShortcutPanePath = "LyricsX/Settings/ClassicPanes/ClassicShortcutSettingsPane.swift"
private let shortcutPagePath = "LyricsX/Settings/Pages/ShortcutSettingsPage.swift"
private let recorderPath = "LyricsX/Settings/Controls/ConflictCheckedShortcutRecorder.swift"

/// The old window's rows, top to bottom: each action's shortcut name and the
/// label beside its recorder. The last label names the settings window as the
/// sidebar page does, where the old one said "preferences".
private let oldWindowRows: [(name: String, label: String)] = [
    ("toggleMenuBarLyrics", "Show / Hide menu bar lyrics:"),
    ("toggleKaraokeLyrics", "Show / Hide karaoke lyrics:"),
    ("showLyricsWindow", "Show lyrics window:"),
    ("increaseOffset", "Increase lyrics offset:"),
    ("decreaseOffset", "Decrease lyrics offset:"),
    ("writeToiTunes", "Write lyrics to iTunes:"),
    ("searchLyrics", "Search lyrics:"),
    ("nextLyricsCandidate", "Switch to next lyrics candidate:"),
    ("wrongLyrics", "Mark as wrong lyrics:"),
    ("togglePreferences", "Show / Hide settings window:"),
]

@Test
func classicShortcutPaneListsTenRecorders() throws {
    let pane = try source(of: classicShortcutPanePath)
    #expect(pane.contains("id: ClassicSettingsPaneIdentifier.shortcut.rawValue"))
    #expect(!pane.contains("Text(verbatim: Self.title)"), "the pane still shows its placeholder")

    // One grid, in the classic panes' scroll view, with a row per action of
    // the shared table: its label, right-aligned in the label column, beside
    // the shared recorder.
    let body = try ApplicationSource.closureBody(startingWith: "var body: some View {", in: pane)
    #expect(
        body.firstMatch(of: /^\s*ClassicSettingsPaneScrollView \{\s*Grid\([^)]*\) \{\s*ForEach\(SettingsShortcutActions\.all, id: \\\.name\) \{ action in\s*GridRow \{\s*Text\(action\.label\)\s*\.frame\(width: Self\.labelColumnWidth, alignment: \.trailing\)\s*\.gridColumnAlignment\(\.trailing\)\s*ConflictCheckedShortcutRecorder\(for: action\.name\) \{\s*Text\(action\.label\)\s*\}/) != nil,
        "the pane is not one grid of the shared actions' labels and recorders: \(body)"
    )
    #expect(body.contains(".frame(width: Self.recorderColumnWidth"), "the recorders are not in the old 250 pt column")
    #expect(pane.firstMatch(of: /static let labelColumnWidth: CGFloat = 300\b/) != nil)
    #expect(pane.firstMatch(of: /static let recorderColumnWidth: CGFloat = 250\b/) != nil)

    // The shared table holds the ten actions in the old window's order.
    let recorder = try source(of: recorderPath)
    let table = try ApplicationSource.closureBody(startingWith: "static var all: [Action] {", in: recorder)
    let rows = table.matches(of: /\(\.(\w+), String\(localized: "([^"]+)"/).map { (name: String($0.output.1), label: String($0.output.2)) }
    #expect(rows.count == 10, "the shared table has \(rows.count) actions")
    #expect(rows.map(\.name) == oldWindowRows.map(\.name))
    #expect(rows.map(\.label) == oldWindowRows.map(\.label))

    // The sidebar page lays out the same table through the same recorder.
    let page = try source(of: shortcutPagePath)
    #expect(page.firstMatch(of: /ForEach\(SettingsShortcutActions\.all, id: \\\.name\) \{ action in\s*ConflictCheckedShortcutRecorder\(for: action\.name\)/) != nil)

    // No layout puts a recorder of its own on screen, which would take a
    // combination another action holds: the shared recorder is the only one.
    var recorderDeclarers: [String] = []
    for path in try ApplicationSource.swiftFiles(under: "LyricsX/Settings") {
        if try source(of: path).contains("KeyboardShortcuts.Recorder") {
            recorderDeclarers.append(path)
        }
    }
    #expect(recorderDeclarers == [recorderPath], "KeyboardShortcuts' recorder is used in \(recorderDeclarers)")
}
