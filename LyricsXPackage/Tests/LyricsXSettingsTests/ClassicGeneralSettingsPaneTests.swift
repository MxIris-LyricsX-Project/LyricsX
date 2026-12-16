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
