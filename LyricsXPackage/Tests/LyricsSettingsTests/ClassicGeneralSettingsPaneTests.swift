import Foundation
import Testing

// The classic General pane lays the preferred player out as the old window
// did: a column per player, its icon above its radio button, and clicking the
// icon chooses the player as clicking the radio button does. The pane and its
// radio button are in the app target, so this reads their sources; how the
// pane looks is checked against the old window's screenshot.

private func classicGeneralPaneSource() throws -> String {
    ApplicationSource.removingComments(
        from: try ApplicationSource.text(of: "LyricsX/Settings/ClassicPanes/ClassicGeneralSettingsPane.swift")
    )
}

private func radioButtonSource() throws -> String {
    ApplicationSource.removingComments(
        from: try ApplicationSource.text(of: "LyricsX/Settings/Controls/RadioButton.swift")
    )
}

@Test
func choosingAPlayerIconSelectsItsRadioButton() throws {
    let pane = try classicGeneralPaneSource()
    let column = try ApplicationSource.functionBody(named: "playerColumn", in: pane)

    // The icon writes the column's player into the choice its radio button
    // shows; the choice applies `PreferredPlayerPolicy`
    // (`choosingAPlayerAppliesPreferredPlayerPolicy`), as the sidebar
    // page's radio group does.
    let iconButton = try #require(
        column.firstMatch(of: /Button \{\s*general\.preferredPlayerChoice = (\w+)\s*\}/),
        "the player's icon does not choose the player: \(column)"
    )
    let radioButton = try #require(
        column.firstMatch(of: /RadioButton\(\s*\w+,\s*value: (\w+),\s*selection: \$general\.preferredPlayerChoice\s*\)/),
        "the player's radio button does not show the preferred player choice: \(column)"
    )
    #expect(iconButton.output.1 == radioButton.output.1, "the icon chooses another player than its radio button shows")
    #expect(iconButton.range.lowerBound < radioButton.range.lowerBound, "the icon is not above its radio button")

    // Every column is one of these: Automatic, and each player after it.
    let columnCalls = pane.matches(of: /\bplayerColumn\(/).count
    #expect(columnCalls == 3, "the columns are not all built by playerColumn (\(columnCalls - 1) calls)")
    #expect(pane.contains("playerIndex: PreferredPlayerPolicy.automaticPlayerIndex"))

    // A radio button sets the selection to its value when clicked, and is on
    // exactly while the selection holds its value: the six of them, sharing
    // the choice, act as one group.
    let radio = try radioButtonSource()
    let update = try ApplicationSource.functionBody(named: "updateNSView", in: radio)
    #expect(update.contains("context.coordinator.action = { selection = value }"), "clicking the radio button does not select its value")
    #expect(update.contains("button.state = selection == value ? .on : .off"), "the radio button is not on exactly while its value is selected")
    #expect(update.contains("button.isEnabled = context.environment.isEnabled"))
}

/// Whether `patterns` all appear in `text`, in this order; a pattern missing
/// from it is recorded as an issue.
private func appearInOrder(_ patterns: [String], in text: String) -> Bool {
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

/// The pane is the old window's General pane, row for row: the preferred
/// player's box on top, then one grid in three groups split by dividers that
/// span both columns — where lyrics come from and go, the language and the
/// global offset; how lyrics are searched; the app's options, with the
/// settings window's style last, after them.
@Test
func classicGeneralPaneShowsTheOldLayout() throws {
    let pane = try classicGeneralPaneSource()
    #expect(pane.contains("id: ClassicSettingsPaneIdentifier.general.rawValue"))
    #expect(!pane.contains("Text(verbatim: Self.title)"), "the pane still shows its placeholder")

    // Whitespace collapsed, so a row reads as one line whatever its wrapping.
    let body = String(try ApplicationSource.closureBody(startingWith: "var body: some View {", in: pane))
        .replacing(/\s+/, with: " ")

    // The player box first, above the grid.
    #expect(appearInOrder([
        "VStack(alignment: .leading, spacing: Self.playerBoxToGridSpacing) { GroupBox {",
        "playerColumn(",
        "ForEach(Self.playerIndices",
        #"} label: { Text("Preferred music player") }"#,
        "Grid(alignment: .leading, horizontalSpacing: Self.columnSpacing, verticalSpacing: Self.rowSpacing) {",
    ], in: body))

    let checkboxRow = "GridRow { emptyLabel "
    let captionRow = "GridRow { emptyLabel caption("
    let divider = "Divider() .gridCellColumns(2)"
    let rows = [
        checkboxRow + #"Toggle("Auto launch & quit with music player", isOn: $general.launchAndQuitWithPlayer)"#,
        #"GridRow { label(Text("Lyrics saving path:")) LyricsSavingLocationPicker() }"#,
        checkboxRow + "LyricsSavingPathText() .frame(width: Self.controlColumnWidth, alignment: .leading) }",
        checkboxRow + #"Toggle("Always ignore saved lyrics and search again", isOn: $general.ignoreCachedLyricsLibrary) }"#,
        captionRow + #"Text("Skips only lyrics LyricsX saved itself, not embedded, beside-track or hand-picked ones. Used anyway when a search finds nothing.")) }"#,
        checkboxRow + #"Toggle("Load lyrics from music file (order: embedded > beside)", isOn: $general.loadLyricsBesideTrack)"#,
        checkboxRow + #"Toggle("Allow writing changes back to lyrics beside the track", isOn: $general.writeBackToLyricsBesideTrack)"#,
        checkboxRow + #"Toggle("Allow writing offset changes back to lyrics embedded in Music", isOn: $general.writeBackOffsetsToEmbeddedLyrics)"#,
        #"GridRow { label(Text("Language (Requires Restart):")) InterfaceLanguagePicker {"#,
        #"GridRow { label(Text("Global offset (ms):")) GlobalLyricsOffsetEditor() }"#,
        divider,
        checkboxRow + #"Toggle("Strict Search", isOn: $general.strictSearchEnabled) }"#,
        captionRow + #"Text("Search result match the exact search term")) }"#,
        checkboxRow + #"Toggle("Strip brackets from search title", isOn: $general.stripSearchTitleBracketsEnabled) }"#,
        captionRow + #"Text("Strip brackets from the title before searching. Strict Search then matches the stripped title.")) }"#,
        checkboxRow + #"Toggle("Prefer bilingual lyrics", isOn: $general.preferBilingualLyrics) }"#,
        #"GridRow { label(Text("Auto Chinese conversion:")) Picker("Auto Chinese conversion:", selection: $general.chineseConversionIndex) {"#,
        divider,
        checkboxRow + "LaunchAtLogin.Toggle {",
        checkboxRow + #"Toggle("Hide Menu Bar Items", isOn: $general.hideMenuBarItems) }"#,
        checkboxRow + #"Toggle("Receive beta updates", isOn: $general.receiveBetaUpdates) }"#,
        #"GridRow { label(Text("Settings window style:")) SettingsWindowStylePicker {"#,
    ]
    #expect(appearInOrder(rows, in: body))

    // Nothing else in the grid: no row or divider besides these.
    let rowCount = rows.filter { $0.hasPrefix("GridRow {") }.count
    #expect(body.matches(of: /\bGridRow \{/).count == rowCount, "the grid has rows the old pane did not")
    #expect(body.matches(of: /\bDivider\(\)/).count == 2, "the grid does not have the old pane's two dividers")
    #expect(body.matches(of: /Divider\(\) \.gridCellColumns\(2\)/).count == 2, "a divider does not span both columns")
}

// The old pane's grid gave every row a fixed height and placed its cells at
// the row's centre or top (`hBJ-hq-S4u` in the old window's storyboard),
// 6 pt apart, a label 17 pt from its control. Without the heights the rows
// close up on each other, which is what the classic pane first did.

/// The old grid's rows from top to bottom, with the three rows the old pane
/// did not have: the saving folder's path under its menu, as tall as a
/// one-line caption's; writing offsets back into Music, as tall as the
/// write-back row above it; and at the end the settings window's style, as
/// tall as the pop-up rows above it.
private let oldGeneralGridRows: [(height: Double, isPlacedAtTop: Bool)] = [
    (30, false), (30, false), (20, true), (20, false), (48, true), (20, true), (20, true), (20, true), (30, false), (30, false),
    (20, false),
    (20, false), (20, true), (20, false), (36, true), (30, false), (30, false),
    (20, false),
    (30, false), (30, false), (30, false),
    (30, false),
]

@Test
func classicGeneralPaneKeepsTheOldRowHeightsAndSpacing() throws {
    let pane = try classicGeneralPaneSource()
    var constants: [String: Double] = [:]
    for match in pane.matches(of: /static let (\w+): CGFloat = (\d+(?:\.\d+)?)\b/) {
        constants[String(match.output.1)] = Double(match.output.2)
    }
    func value(of constantName: Substring) -> Double? {
        constants[String(constantName)]
    }

    let body = String(try ApplicationSource.closureBody(startingWith: "var body: some View {", in: pane))
    let gridStart = try #require(body.range(of: "Grid(alignment:"), "the pane has no grid")
    let grid = body[gridStart.lowerBound...]
    let gridHeader = try #require(
        grid.firstMatch(of: /^Grid\(alignment: \.leading, horizontalSpacing: Self\.(\w+), verticalSpacing: Self\.(\w+)\)/),
        "the grid does not centre its rows' cells or does not name its spacing"
    )
    #expect(value(of: gridHeader.output.1) == 17, "a label is not 17 pt from its control")
    #expect(value(of: gridHeader.output.2) == 6, "the rows are not the old 6 pt apart")

    let rows = grid.matches(of: /\.classicGridRowHeight\(Self\.(\w+)(, yPlacement: \.top)?\)/).map {
        (height: value(of: $0.output.1) ?? -1, isPlacedAtTop: $0.output.2 != nil)
    }
    #expect(rows.map(\.height) == oldGeneralGridRows.map(\.height), "the rows are not the old rows' heights")
    #expect(rows.map(\.isPlacedAtTop) == oldGeneralGridRows.map(\.isPlacedAtTop), "the rows do not place their cells as the old rows did")
    let rowCount = grid.matches(of: /\bGridRow \{/).count + grid.matches(of: /\bDivider\(\)/).count
    #expect(rowCount == rows.count, "\(rowCount - rows.count) rows have no height of their own")

    #expect(body.contains("VStack(alignment: .leading, spacing: Self.playerBoxToGridSpacing)"))
    #expect(constants["playerBoxToGridSpacing"] == 10, "the grid is not 10 pt under the box")
    #expect(constants["topMargin"] == 24 && constants["sideMargin"] == 20 && constants["bottomMargin"] == 20, "the pane's margins are not the old ones")
}
