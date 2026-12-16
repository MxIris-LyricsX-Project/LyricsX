import Foundation
import Testing

// The classic Filter pane lays the lyrics filter out as the old window's
// Filter pane did — the switch, what it does, the keywords in a list without a
// header and with alternating rows, small + and − buttons against the list's
// bottom edge, Reset at the bottom right — but edits the keywords as the
// sidebar page does, not as the old pane did: through the same shared control,
// so both styles show and store one list under `FilterKeywordList`'s rules
// (every edit stored at once, + adds a blank row to type into). The pane and
// its controls are in the app target, so this reads their sources.

private func source(of relativePath: String) throws -> String {
    try ApplicationSource.text(of: relativePath)
}

private let classicFilterPanePath = "LyricsX/Settings/ClassicPanes/ClassicFilterSettingsPane.swift"
private let filterPagePath = "LyricsX/Settings/Pages/FilterSettingsPage.swift"
private let editorPath = "LyricsX/Settings/Controls/FilterKeywordListEditor.swift"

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
func classicFilterPaneEditsTheSameKeywords() throws {
    let pane = try source(of: classicFilterPanePath)
    #expect(pane.contains("id: ClassicSettingsPaneIdentifier.filter.rawValue"))
    #expect(!pane.contains("Text(verbatim: Self.title)"), "the pane still shows its placeholder")

    // The old rows, in the old order: the switch, the note, the keywords in
    // the shared control's classic look.
    let body = try ApplicationSource.closureBody(startingWith: "var body: some View {", in: pane)
    #expect(appearInOrder([
        #"Toggle("Enable lyrics filter", isOn: $lyricsFilterEnabled)"#,
        #"Text("Lyrics lines matching following rules will be ignored. Use \"/\" to start a regular expression.")"#,
        ".foregroundStyle(.secondary)",
        "FilterKeywordListEditor(style: .classic)",
    ], in: body))

    // Both styles bind the same switch and lay out the same control.
    let page = try source(of: filterPagePath)
    for (path, text) in [(classicFilterPanePath, pane), (filterPagePath, page)] {
        #expect(text.firstMatch(of: /@Setting\(\\\.filter\.lyricsFilterEnabled\)\s*private var lyricsFilterEnabled\b/) != nil, "\(path) does not bind the filter's switch")
    }
    #expect(page.contains("FilterKeywordListEditor()"))

    // Only the shared control reads, edits and stores the keywords: no layout
    // keeps a list of its own, which the other style would not see.
    var keywordEditors: [String] = []
    for path in try ApplicationSource.swiftFiles(under: "LyricsX/Settings") {
        let text = try source(of: path)
        if text.contains("lyricsFilterKeys") || text.contains("FilterKeywordList(") {
            keywordEditors.append(path)
        }
    }
    #expect(keywordEditors == [editorPath], "the keywords are edited in \(keywordEditors)")

    // In the control, both looks show the one list, which stores the edits,
    // and run the same actions; only where the buttons go differs.
    let editor = try source(of: editorPath)
    let editorType = try ApplicationSource.typeBody(named: "FilterKeywordListEditor", in: editor)
    let style = try ApplicationSource.typeBody(named: "Style", in: String(editorType))
    #expect(style.firstMatch(of: /case sidebar\b/) != nil && style.firstMatch(of: /case classic\b/) != nil)
    let editorBody = try ApplicationSource.closureBody(startingWith: "var body: some View {", in: String(editorType))
    let styleCases = try #require(editorBody.firstMatch(of: /case \.sidebar:([\s\S]*?)case \.classic:([\s\S]*)/))
    #expect(appearInOrder([
        "keywordTable",
        #"Button("Add Keyword", systemImage: "plus", action: addKeyword)"#,
        #"Button("Remove Keyword", systemImage: "minus", action: removeKeyword)"#,
        #"Button("Reset", action: resetKeywords)"#,
    ], in: styleCases.output.1))
    #expect(appearInOrder([
        "keywordTable",
        "classicEditingButtons",
        "Spacer()",
        #"Button("Reset", action: resetKeywords)"#,
    ], in: styleCases.output.2))
    let classicButtons = try ApplicationSource.closureBody(startingWith: "private var classicEditingButtons: some View {", in: String(editorType))
    #expect(appearInOrder(["Button(action: addKeyword)", "Button(action: removeKeyword)", ".disabled(removableRowIdentifier == nil)"], in: classicButtons))

    // The one list: no header, alternating rows, and every edit stored.
    let table = try ApplicationSource.closureBody(startingWith: "private var keywordTable: some View {", in: String(editorType))
    #expect(appearInOrder([
        "List(selection: $selectedRowIdentifier) {",
        ".listStyle(.bordered)",
        ".alternatingRowBackgrounds()",
        ".onChange(of: keywordList) {",
        "storeEditedKeywords()",
        ".onDisappear(perform: storeEditedKeywords)",
        ".onSettingsWindowClose(perform: storeEditedKeywords)",
    ], in: table))
    #expect(table.firstMatch(of: /\bheader\b|Section\(/) == nil, "the keyword list has a header")

    // + adds a blank row and puts the cursor in it, in both looks.
    let add = try ApplicationSource.functionBody(named: "addKeyword", in: editor)
    #expect(appearInOrder(["keywordList.appendBlankRow()", "focusedRowIdentifier = addedRowIdentifier"], in: add))
}
