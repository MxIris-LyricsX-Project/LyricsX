import Foundation
import Testing

// The classic Source pane lays the lyrics sources out as the old window's
// Source pane did: the three ranking modes, what dragging does, the sources in
// a table with a header — a Priority column of row numbers beside a Source
// column of switches — and the playing app's own service bonus with its note
// indented under it. The table is the sidebar page's shared control in its
// classic look, so both styles drag and switch sources under one set of rules
// (`LyricsSourceList`, tested in `LyricsSourceListTests`). The pane and its
// controls are in the app target, so this reads their sources; how the pane
// looks is checked against the old window's inventory.

private func source(of relativePath: String) throws -> String {
    try ApplicationSource.text(of: relativePath)
}

private let classicSourcePanePath = "LyricsX/Settings/ClassicPanes/ClassicSourceSettingsPane.swift"
private let lyricsSourcesPagePath = "LyricsX/Settings/Pages/LyricsSourcesSettingsPage.swift"
private let editorPath = "LyricsX/Settings/Controls/LyricsSourceListEditor.swift"

/// Whether `patterns` all appear in `text`, in this order; a pattern missing
/// from it is recorded as an issue.
private func appearInOrder(_ patterns: [String], in text: Substring) -> Bool {
    var searchStart = text.startIndex
    for pattern in patterns {
        guard let range = text.range(of: pattern, range: searchStart ..< text.endIndex) else {
            Issue.record("no \(pattern) after the patterns before it in \(text)")
            return false
        }
        searchStart = range.upperBound
    }
    return true
}

@Test
func classicSourcePaneShowsPriorityNumbers() throws {
    let pane = try source(of: classicSourcePanePath)
    #expect(pane.contains("id: ClassicSettingsPaneIdentifier.source.rawValue"))
    #expect(!pane.contains("Text(verbatim: Self.title)"), "the pane still shows its placeholder")

    // The old rows, in the old order: the modes, the note, the table in its
    // classic look, the bonus and its note, indented under it.
    let body = try ApplicationSource.closureBody(startingWith: "var body: some View {", in: pane)
    #expect(appearInOrder([
        "LyricsSourceOrderingModePicker()",
        #"Text("Drag rows to reorder source priority. Scores within 0.02 of each other count as tied.")"#,
        ".foregroundStyle(.secondary)",
        "LyricsSourceListEditor(showsPriorityColumn: true)",
        #"Toggle("Prefer lyrics from the playing app's own service", isOn: $lyricsSources.playerLyricsSourceBoostEnabled)"#,
        #"Text("While QQ Music, NetEase Cloud Music, Kugou or Music plays, lyrics from its own service score 0.1 higher.")"#,
        ".foregroundStyle(.secondary)",
        ".padding(.leading, 16)",
    ], in: body))

    // The sidebar page keeps the list without a header.
    #expect(try source(of: lyricsSourcesPagePath).contains("LyricsSourceListEditor()"))

    // The classic look puts a header over the list: Priority, then Source,
    // under the classic pane's own key ("歌词源", not the search panel's
    // "来源"; `theClassicSourcePaneKeepsTheOldWindowsWording`).
    let editor = try source(of: editorPath)
    let editorType = try ApplicationSource.typeBody(named: "LyricsSourceListEditor", in: editor)
    #expect(editorType.firstMatch(of: /init\(showsPriorityColumn: Bool = false\)/) != nil)
    let editorBody = try ApplicationSource.closureBody(startingWith: "var body: some View {", in: String(editorType))
    #expect(appearInOrder(["if showsPriorityColumn {", "classicHeader", "sourceTable", "} else {", "sourceTable"], in: editorBody))
    let header = try ApplicationSource.closureBody(startingWith: "private var classicHeader: some View {", in: String(editorType))
    #expect(appearInOrder([#"Text("Priority")"#, "Divider()", #"Text(String(localized: "classicSettings.lyricsSource", defaultValue: "Source""#], in: header))

    // Every row starts with its number, in its own column in the classic
    // look, dimmed where the order is out of play.
    let table = try ApplicationSource.closureBody(startingWith: "private var sourceTable: some View {", in: String(editorType))
    #expect(appearInOrder([
        "ForEach(Array(sourceList.sources.enumerated()), id: \\.element) { index, source in",
        "priorityNumber(index + 1, isDimmed: !canReorder)",
        "Toggle(source.displayName, isOn: sourceSwitch(for: source))",
    ], in: table))
    let number = try ApplicationSource.functionBody(named: "priorityNumber", in: String(editorType))
    #expect(appearInOrder([
        "Text(number, format: .number)",
        "isDimmed ? HierarchicalShapeStyle.tertiary : HierarchicalShapeStyle.primary",
        "if showsPriorityColumn {",
        "width: Self.priorityColumnWidth",
    ], in: number))
}

@Test
func dragIsDisabledOutsideSourceOrderModes() throws {
    let editor = try source(of: editorPath)
    let editorType = try ApplicationSource.typeBody(named: "LyricsSourceListEditor", in: editor)
    let table = try ApplicationSource.closureBody(startingWith: "private var sourceTable: some View {", in: String(editorType))

    // Both looks show this one list: one drag, allowed by the package's rule
    // (`dragReorderIsOnlyAvailableInModesUsingSourceOrder` in
    // `LyricsSourceListTests`), which also dims the numbers.
    #expect(table.contains("let canReorder = LyricsSourceList.canReorder(in: orderingMode)"))
    #expect(table.contains(".onMove(perform: canReorder ? moveSources : nil)"))
    #expect(editor.matches(of: /\.onMove\(/).count == 1, "the editor has more than one drag")
    #expect(editor.matches(of: /\bList\b\s*\{/).count == 1, "the editor has more than one list")
    let move = try ApplicationSource.functionBody(named: "moveSources", in: String(editorType))
    #expect(move.contains("editedSourceList.moveSources(fromOffsets: offsets, toOffset: destination, in: orderingMode)"))

    // The switches stay usable in every mode.
    #expect(table.firstMatch(of: /\.disabled\(/) == nil, "a row is disabled in some mode")

    // Only the shared control writes the order and the switches: no layout
    // keeps rules of its own, which the other style would not follow.
    var listEditors: [String] = []
    for path in try ApplicationSource.swiftFiles(under: "LyricsX/Settings") {
        let text = try source(of: path)
        if text.contains("lyricsSourcePriorityOrder") || text.contains("disabledLyricsSources") || text.contains("LyricsSourceList(") {
            listEditors.append(path)
        }
    }
    #expect(listEditors == [editorPath], "the source list is edited in \(listEditors)")
}

/// The playing app's own service bonus changes nothing when lyrics are
/// ranked by source order first, so both styles disable its switch in that
/// mode, and only then.
@Test
func bothStylesDisableTheOwnServiceBonusInSourceOrderFirstMode() throws {
    for path in [classicSourcePanePath, lyricsSourcesPagePath] {
        let text = try source(of: path)
        let binding = try #require(text.range(of: "isOn: $lyricsSources.playerLyricsSourceBoostEnabled"), "\(path) has no bonus switch")
        let toggle = try #require(text.range(of: "Toggle(", options: .backwards, range: text.startIndex ..< binding.lowerBound))
        let modifiers = try ApplicationSource.viewExpression(at: toggle.lowerBound, in: text).modifiers(named: "disabled")
        #expect(modifiers == [".disabled(orderingMode == .sourceFirst)"], "\(path) disables the bonus switch by \(modifiers)")
        #expect(
            text.firstMatch(of: /private var orderingMode: LyricsSourceOrderingMode \{\s*LyricsSourceOrderingMode\(storedRawValue: lyricsSources\.lyricsSourceOrderingMode\)\s*\}/) != nil,
            "\(path) does not read the mode as the other style does"
        )
    }
}
