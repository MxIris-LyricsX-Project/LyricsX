import Foundation
import Testing

// The classic Display pane lays the desktop lyrics and the lyrics window out
// as the old window's Display pane did: two tabs, Karaoke and Window, with the
// old rows in the old order, a read-only font field with the font panel's
// button at its end, and the colour wells side by side with a label under
// each. The pane and its controls are in the app target, so this reads their
// sources; how the pane looks is checked against the old window's inventory.

private func source(of relativePath: String) throws -> String {
    try ApplicationSource.text(of: relativePath)
}

private let classicDisplayPanePath = "LyricsX/Settings/ClassicPanes/ClassicDisplaySettingsPane.swift"
private let fontPickerButtonPath = "LyricsX/Settings/Controls/FontPickerButton.swift"
private let desktopLyricsFontPickerPath = "LyricsX/Settings/Controls/DesktopLyricsFontPicker.swift"
private let desktopLyricsPagePath = "LyricsX/Settings/Pages/DesktopLyricsSettingsPage.swift"
private let lyricsWindowPagePath = "LyricsX/Settings/Pages/LyricsWindowSettingsPage.swift"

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
func classicDisplayPaneHasKaraokeAndWindowTabs() throws {
    let pane = try source(of: classicDisplayPanePath)
    #expect(pane.contains("id: ClassicSettingsPaneIdentifier.display.rawValue"))

    // The body is a tab view with the two old tabs, Karaoke first.
    let body = try ApplicationSource.typeBody(named: "ClassicDisplaySettingsPane", in: pane)
    #expect(
        body.firstMatch(of: /TabView \{\s*karaokeTab\s*\.tabItem \{\s*Text\("Karaoke"\)\s*\}\s*windowTab\s*\.tabItem \{\s*Text\("Window"\)\s*\}/) != nil,
        "the pane is not a tab view of Karaoke and Window: \(body)"
    )
    #expect(!pane.contains("Text(verbatim: Self.title)"), "the pane still shows its placeholder")

    // Karaoke: the three switches, then "Disable lyrics when:" beside the
    // first of the three things that hide the lyrics; under a divider the
    // font field with its fallback, then the four colour wells.
    let karaoke = try ApplicationSource.closureBody(startingWith: "private var karaokeTab: some View {", in: pane)
    #expect(appearInOrder([
        #"Toggle("Draggable", isOn: $desktopLyrics.desktopLyricsDraggable)"#,
        #"Toggle("One line mode", isOn: $desktopLyrics.desktopLyricsOneLineMode)"#,
        #"Toggle("Vertical mode", isOn: $desktopLyrics.desktopLyricsVerticalMode)"#,
        #"Toggle("Mouse passing by", isOn: $desktopLyrics.hideLyricsWhenMousePassingBy)"#,
        #"Toggle("Music is not playing", isOn: $desktopLyrics.disableLyricsWhenPaused)"#,
        #"Toggle("Taking a screenshot", isOn: $desktopLyrics.disableLyricsWhenSreenShot)"#,
        "Divider()",
        #"label(Text("Font:"), width: Self.fontLabelColumnWidth)"#,
        "DesktopLyricsFontPicker(style: .field(accessibilityLabel: String(localized: \"Font:\")))",
        "DesktopLyricsFontFallbackRow()",
        #"colorWell(Text("Background"), selection: $desktopLyrics.desktopLyricsBackgroundColor.color"#,
        #"colorWell(Text("Lyrics"), selection: $desktopLyrics.desktopLyricsColor.color"#,
        #"colorWell(Text("Progress"), selection: $desktopLyrics.desktopLyricsProgressColor.color"#,
        #"colorWell(Text("Shadow"), selection: $desktopLyrics.desktopLyricsShadowColor.color"#,
    ], in: karaoke))
    #expect(
        karaoke.firstMatch(of: /GridRow \{\s*label\(Text\("Disable lyrics when:"\), width: Self\.switchLabelColumnWidth\)\s*Toggle\("Mouse passing by", isOn: \$desktopLyrics\.hideLyricsWhenMousePassingBy\)\s*\}/) != nil,
        "\"Disable lyrics when:\" is not on the row of Mouse passing by"
    )

    // Each colour well has its name under it, not beside it.
    let colorWell = try ApplicationSource.functionBody(named: "colorWell", in: pane)
    #expect(appearInOrder(["VStack", "ColorPicker(selection: selection, supportsOpacity: supportsOpacity) {", "title", ".labelsHidden()", "title"], in: colorWell))

    // Window: the font field, then the two colours. "Highlight:" is spelled
    // right, as the sidebar page spells it.
    let window = try ApplicationSource.closureBody(startingWith: "private var windowTab: some View {", in: pane)
    #expect(appearInOrder([
        #"label(Text("Font:"), width: Self.fontLabelColumnWidth)"#,
        "FontPickerButton(\n",
        "style: .field(accessibilityLabel: String(localized: \"Font:\")),",
        "fontName: $lyricsWindow.lyricsWindowFontName,",
        "fontSize: $lyricsWindow.lyricsWindowFontSize",
        #"label(Text("Text:"), width: Self.fontLabelColumnWidth)"#,
        #"ColorPicker("Text:", selection: $lyricsWindow.lyricsWindowTextColor.color"#,
        #"label(Text("Highlight:"), width: Self.fontLabelColumnWidth)"#,
        #"ColorPicker("Highlight:", selection: $lyricsWindow.lyricsWindowHighlightColor.color"#,
    ], in: window))
    #expect(!pane.contains("Hightlight"))
}

@Test
func fontFieldOpensTheFontPanel() throws {
    let button = try source(of: fontPickerButtonPath)

    // Two looks of one control: the sidebar's button and the classic
    // read-only field.
    let style = try ApplicationSource.typeBody(named: "Style", in: button)
    #expect(style.firstMatch(of: /case button\b/) != nil && style.firstMatch(of: /case field\b/) != nil)

    // Both open the font panel the same way: the button is the action, the
    // field's embedded button calls it.
    let fontPickerButton = try ApplicationSource.typeBody(named: "FontPickerButton", in: button)
    #expect(
        fontPickerButton.firstMatch(of: /switch style \{\s*case \.button:\s*Button\(action: showFontPanel\)[\s\S]*?case let \.field\(accessibilityLabel\):\s*FontField\(text: fontDescription, accessibilityLabel: accessibilityLabel, showFontPanel: showFontPanel\)/) != nil,
        "the two looks do not both open the font panel through showFontPanel: \(fontPickerButton)"
    )
    let showFontPanel = try ApplicationSource.functionBody(named: "showFontPanel", in: button)
    #expect(showFontPanel.contains("fontPanelTarget.receiveFontPanelChanges("))

    // The field is a text field nobody can edit, with a button at its end
    // that runs what the latest update gave it.
    let field = try ApplicationSource.typeBody(named: "FontField", in: button)
    let make = try ApplicationSource.functionBody(named: "makeNSView", in: String(field))
    #expect(make.contains("textField.isEditable = false"))
    #expect(make.contains("action: #selector(FontFieldButtonTarget.performAction(_:))"))
    #expect(make.contains("target: context.coordinator"))
    let update = try ApplicationSource.functionBody(named: "updateNSView", in: String(field))
    #expect(update.contains("context.coordinator.action = showFontPanel"))
    #expect(update.contains("textField.stringValue = text"))

    // The panel sends its changes to the target, which opens it on the
    // current font.
    let target = try ApplicationSource.functionBody(named: "receiveFontPanelChanges", in: button)
    #expect(appearInOrder(["fontManager.target = self", "fontManager.setSelectedFont(currentFont(), isMultiple: false)", "fontManager.orderFrontFontPanel(self)"], in: target))
}

/// VoiceOver reads the classic font field by the label beside it, as it
/// reads the sidebar's font button by its row: the field's look cannot be
/// chosen without a label, the field gives it to its text field, and both
/// classic fields pass the "Font:" their row shows.
@Test
func classicFontFieldsHaveAnAccessibilityLabel() throws {
    let button = try source(of: fontPickerButtonPath)
    let style = try ApplicationSource.typeBody(named: "Style", in: button)
    #expect(style.firstMatch(of: /case field\(accessibilityLabel: String\)/) != nil, "the field look does not take an accessibility label")

    let fontPickerButton = try ApplicationSource.typeBody(named: "FontPickerButton", in: button)
    #expect(
        fontPickerButton.firstMatch(of: /case let \.field\(accessibilityLabel\):\s*FontField\(text: fontDescription, accessibilityLabel: accessibilityLabel, showFontPanel: showFontPanel\)/) != nil,
        "the field look does not hand its label to the field: \(fontPickerButton)"
    )
    let field = try ApplicationSource.typeBody(named: "FontField", in: button)
    #expect(field.firstMatch(of: /let accessibilityLabel: String\b/) != nil)
    let update = try ApplicationSource.functionBody(named: "updateNSView", in: String(field))
    #expect(update.contains("textField.setAccessibilityLabel(accessibilityLabel)"), "the text field does not get the label")

    // Both classic fields pass their row's label; the desktop lyrics' picker
    // passes its style, label included, to the button.
    let pane = try source(of: classicDisplayPanePath)
    let labelledField = #".field(accessibilityLabel: String(localized: "Font:"))"#
    #expect(pane.matches(of: /\.field\b/).count == 2, "the pane shows other than two font fields")
    #expect(pane.ranges(of: labelledField).count == 2, "a classic font field does not pass the label \"Font:\"")
    #expect(try source(of: desktopLyricsFontPickerPath).contains("style: style,"))
}

/// Changing the desktop lyrics' font makes the old one the fallback, in
/// either style: the rule is applied in one shared control, which both
/// layouts show, and nowhere else.
@Test
func bothStylesKeepTheOldDesktopLyricsFontAsTheFallback() throws {
    let picker = try source(of: desktopLyricsFontPickerPath)
    let pickerBody = try ApplicationSource.typeBody(named: "DesktopLyricsFontPicker", in: picker)
    #expect(appearInOrder([
        "FontPickerButton(",
        "style: style,",
        "fontName: $desktopLyrics.desktopLyricsFontName,",
        "fontSize: $desktopLyrics.desktopLyricsFontSize",
        "desktopLyrics.desktopLyricsFontNameFallback = DesktopLyricsFontFallbackPolicy.fallbackFontNames(",
        "desktopLyrics.desktopLyricsFontNameFallback,",
        "afterChangingFrom: oldFont,",
        "to: newFont",
    ], in: pickerBody))

    var policyCallers: [String] = []
    var desktopLyricsFontWriters: [String] = []
    for path in try ApplicationSource.swiftFiles(under: "LyricsX/Settings") {
        let text = try source(of: path)
        if text.contains("DesktopLyricsFontFallbackPolicy") {
            policyCallers.append(path)
        }
        if text.firstMatch(of: /\$desktopLyrics\.desktopLyricsFont(?:Name|Size)\b/) != nil {
            desktopLyricsFontWriters.append(path)
        }
    }
    #expect(policyCallers == [desktopLyricsFontPickerPath], "the fallback rule is applied in \(policyCallers)")
    #expect(desktopLyricsFontWriters == [desktopLyricsFontPickerPath], "the desktop lyrics font is bound in \(desktopLyricsFontWriters)")

    #expect(try source(of: desktopLyricsPagePath).contains("DesktopLyricsFontPicker()"))
    #expect(try source(of: classicDisplayPanePath).contains(#"DesktopLyricsFontPicker(style: .field(accessibilityLabel: String(localized: "Font:")))"#))
}

/// Each colour, as a pattern: the binding it is chosen through and whether it
/// takes opacity.
private func colorOpacities(in text: String) -> [String: String] {
    var opacities: [String: String] = [:]
    for match in text.matches(of: /selection: \$(\w+\.\w+)\.color,\s*supportsOpacity: (true|false)/) {
        opacities[String(match.output.1)] = String(match.output.2)
    }
    return opacities
}

/// The classic pane's colour wells take opacity exactly where the sidebar
/// pages' do: Background, Shadow and the lyrics window's two colours, as the
/// old window's alpha wells did, and not Lyrics or Progress.
@Test
func classicColorWellsTakeOpacityAsTheSidebarPagesDo() throws {
    let sidebar = colorOpacities(in: try source(of: desktopLyricsPagePath))
        .merging(colorOpacities(in: try source(of: lyricsWindowPagePath))) { first, _ in first }
    let classic = colorOpacities(in: try source(of: classicDisplayPanePath))
    #expect(sidebar.count == 6, "the sidebar pages choose \(sidebar.keys.sorted())")
    #expect(classic == sidebar)
    #expect(sidebar["desktopLyrics.desktopLyricsBackgroundColor"] == "true")
    #expect(sidebar["desktopLyrics.desktopLyricsShadowColor"] == "true")
    #expect(sidebar["desktopLyrics.desktopLyricsColor"] == "false")
    #expect(sidebar["desktopLyrics.desktopLyricsProgressColor"] == "false")
    #expect(sidebar["lyricsWindow.lyricsWindowTextColor"] == "true")
    #expect(sidebar["lyricsWindow.lyricsWindowHighlightColor"] == "true")
}
