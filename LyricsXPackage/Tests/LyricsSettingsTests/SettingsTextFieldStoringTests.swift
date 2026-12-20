import Foundation
import Testing

// A settings text field stores its text when editing ends, as the old
// window's fields did: on Return, when the field loses focus, when it goes
// away, and when the settings window closes (rule 7 in
// Documentations/Internal/SettingsWindow.md). Closing the window only orders
// it out and keeps its pages, so a field neither loses focus nor disappears
// then; `LyricsXSettingsWindowController` ends editing and tells the views
// instead.
//
// Each text field lives in a shared control in `LyricsX/Settings/Controls/`
// that both window styles lay out, and the control carries all four of its
// storing moments, so no layout can forget one. These tests check every text
// field anywhere under `LyricsX/Settings/` — a control, a page or a classic
// pane — against the view type that declares it. The views are in the app
// target, so these read their sources.

/// Folders whose text fields store their own way: the sheets store on their
/// buttons (AI translation's "Save") or on Return and focus loss with "Done"
/// ending editing (the offsets), and the window cannot close while a sheet is
/// up (`SettingsWindowToggleTests`).
private let foldersStoringTheirOwnWay = ["LyricsX/Settings/Sheets/"]

/// Controls whose text fields store every change as it is typed, so neither
/// Return nor focus loss has anything left to store: the Filter keywords. A
/// change reaches the settings on the view's next update, which a closed
/// window may not get, so going away and closing the window still store what
/// the fields hold, through the same action as the change.
private let controlsStoringAsTyped: Set<String> = ["FilterKeywordListEditor"]

/// The controls the scan has to find text fields in, so a change to how they
/// are written cannot make it find none.
private let knownTextFieldControls: Set<String> = [
    "GlobalLyricsOffsetEditor",
    "LyricsSourceTokenTextField",
    "FilterKeywordListEditor",
    "DisplayLanguageField",
    "TargetLanguageField",
    "OverrideTextField",
]

/// A text field found in a settings view, with what reaches it from the view
/// type that declares it.
private struct SettingsTextField {
    /// "File.swift TypeName field 2".
    let name: String
    /// The file declaring the field, relative to `LyricsX/`.
    let path: String
    /// The innermost type declaring the field.
    let typeName: String
    /// The type's body.
    let typeBody: Substring
    let expression: ApplicationSource.ViewExpression
    /// The field's own modifiers, then those on the views around it inside
    /// its type.
    let reachingModifiers: [Substring]
}

/// The name and body of the innermost class, struct or enum in `source` whose
/// body holds `position`.
private func innermostType(holding position: String.Index, in source: String) throws -> (name: String, body: Substring)? {
    var innermost: (name: String, body: Substring)?
    for declaration in source.matches(of: /\b(?:class|struct|enum)\s+(\w+)/) {
        let name = String(declaration.output.1)
        let body = try ApplicationSource.typeBody(named: name, in: source)
        guard body.startIndex <= position, position < body.endIndex else { continue }
        if let current = innermost, current.body.startIndex >= body.startIndex {
            continue
        }
        innermost = (name, body)
    }
    return innermost
}

/// Every text field under `LyricsX/Settings/`, outside the sheets.
private func settingsTextFields() throws -> [SettingsTextField] {
    var fields: [SettingsTextField] = []
    for path in try ApplicationSource.swiftFiles(under: "LyricsX/Settings")
    where !foldersStoringTheirOwnWay.contains(where: path.hasPrefix) {
        let fileName = URL(filePath: path).lastPathComponent
        let source = try ApplicationSource.text(of: path)
        let fieldStarts = source.matches(of: /\b(?:TextField|SecureField)\(/).map(\.range.lowerBound)
        for (fieldNumber, fieldStart) in fieldStarts.enumerated() {
            let type = try #require(try innermostType(holding: fieldStart, in: source), "\(fileName): a text field outside every type")
            let expression = try ApplicationSource.viewExpression(at: fieldStart, in: source)
            let enclosingModifiers = try ApplicationSource.modifiersOnEnclosingViews(of: fieldStart, in: source)
                .filter { type.body.startIndex <= $0.startIndex && $0.endIndex <= type.body.endIndex }
            fields.append(SettingsTextField(
                name: "\(fileName) \(type.name) field \(fieldNumber + 1)",
                path: path,
                typeName: type.name,
                typeBody: type.body,
                expression: expression,
                reachingModifiers: expression.modifiers + enclosingModifiers
            ))
        }
    }
    return fields
}

/// The action a modifier is given — `.onSubmit(commit)`,
/// `.onSubmit(perform: commit)`, `.onSubmit { offsetField.store() }` — as
/// `commit` or `offsetField.store`; `nil` for anything else.
private func action(of modifier: Substring) -> String? {
    if let passed = modifier.firstMatch(of: /^\.\w+\((?:perform:\s*)?(?:self\.)?([\w.]+)\)$/) {
        return String(passed.output.1)
    }
    if let called = modifier.firstMatch(of: /^\.\w+\s*\{\s*(?:self\.)?([\w.]+)\(\)\s*\}$/) {
        return String(called.output.1)
    }
    return nil
}

/// Whether `code` runs `action`: passes it, or calls it.
private func runs(_ action: String, in code: Substring) -> Bool {
    let pattern = #"(?:^|[^\w.])(?:self\.)?"# + NSRegularExpression.escapedPattern(for: action) + #"(?!\w)"#
    return (try? Regex(pattern)).map { code.firstMatch(of: $0) != nil } ?? false
}

/// What the field's text is bound to, up to the first dot: `offsetField` for
/// `text: $offsetField.text`, `row` for `text: $row.keyword`.
private func boundRoot(of field: SettingsTextField) -> String? {
    field.expression.text.firstMatch(of: /text: \$(\w+)/).map { String($0.output.1) }
}

/// Whether `action` stores what the field edits: it is a method of the
/// field's bound model, or a function of the field's type that touches the
/// model.
private func stores(_ action: String, theTextOf field: SettingsTextField) -> Bool {
    guard let root = boundRoot(of: field) else { return false }
    if action.hasPrefix(root + ".") {
        return true
    }
    guard !action.contains("."),
          let body = try? ApplicationSource.functionBody(named: action, in: String(field.typeBody))
    else { return false }
    return body.contains(root + ".")
}

/// Whether one of `modifiers` named `name` — `onDisappear`, without the dot —
/// runs `action`.
private func anyModifier(in modifiers: [Substring], named name: String, runs action: String) -> Bool {
    modifiers.contains { modifier in
        modifier.hasPrefix("." + name) && !(modifier.dropFirst(name.count + 1).first.map { $0.isLetter || $0.isNumber || $0 == "_" } ?? false)
            && runs(action, in: modifier)
    }
}

/// What is wrong with how `field` stores its text, if anything.
private func storingProblems(of field: SettingsTextField) throws -> [String] {
    var problems: [String] = []
    let modifiers = field.reachingModifiers

    if controlsStoringAsTyped.contains(field.typeName) {
        // Every change, going away and closing the window: one action.
        let changes = modifiers.filter { $0.hasPrefix(".onChange(of:") }
        guard let disappear = modifiers.first(where: { $0.hasPrefix(".onDisappear") }), let storing = action(of: disappear) else {
            return ["\(field.name): going away does not store the text"]
        }
        if !changes.contains(where: { runs(storing, in: $0) }) {
            problems.append("\(field.name): a change does not run \(storing)")
        }
        if !anyModifier(in: modifiers, named: "onSettingsWindowClose", runs: storing) {
            problems.append("\(field.name): closing the settings window does not run \(storing)")
        }
        return problems
    }

    // Return names the action, which the other three moments then have to run.
    guard let submit = modifiers.first(where: { $0.firstMatch(of: /^\.onSubmit(?!\w)/) != nil }), let storing = action(of: submit) else {
        return ["\(field.name): Return does not store the text"]
    }
    if !stores(storing, theTextOf: field) {
        problems.append("\(field.name): Return runs \(storing), which does not store the text the field edits")
    }
    if !anyModifier(in: modifiers, named: "onDisappear", runs: storing) {
        problems.append("\(field.name): going away does not run \(storing)")
    }
    if !anyModifier(in: modifiers, named: "onSettingsWindowClose", runs: storing) {
        problems.append("\(field.name): closing the settings window does not run \(storing)")
    }

    // Focus loss: the field is focused through a focus state of its type,
    // and a change of that state runs the action.
    guard let focusState = field.expression.modifiers(named: "focused").lazy
        .compactMap({ $0.firstMatch(of: /^\.focused\((?:self\.)?\$(\w+)/)?.output.1 }).first
    else {
        problems.append("\(field.name): no focus state")
        return problems
    }
    if field.typeBody.firstMatch(of: try Regex(#"@FocusState\s+(?:private\s+)?var\s+"# + focusState + #"\b"#)) == nil {
        problems.append("\(field.name): \(focusState) is not a @FocusState of \(field.typeName)")
    }
    let focusChange = try Regex(#"^\.onChange\(of: (?:self\.)?"# + focusState + #"\)"#)
    if !modifiers.contains(where: { $0.firstMatch(of: focusChange) != nil && runs(storing, in: $0) }) {
        problems.append("\(field.name): losing focus does not run \(storing)")
    }
    return problems
}

@Test
func textFieldControlsStoreWhenEditingEnds() throws {
    let fields = try settingsTextFields()
    #expect(
        Set(fields.map(\.typeName)).isSuperset(of: knownTextFieldControls),
        "the scan found text fields only in \(fields.map(\.name))"
    )
    #expect(fields.count >= knownTextFieldControls.count, "the scan found only \(fields.map(\.name))")
    let problems = try fields.flatMap(storingProblems(of:))
    #expect(problems.isEmpty, "\(problems)")
}

/// The text fields are the shared controls': a page or a classic pane lays
/// out a control, and never declares a text field of its own, which would
/// leave the two styles storing it differently.
@Test
func onlyTheSharedControlsDeclareSettingsTextFields() throws {
    let fieldsOutsideControls = try settingsTextFields()
        .filter { !$0.path.hasPrefix("LyricsX/Settings/Controls/") }
        .map(\.name)
    #expect(fieldsOutsideControls.isEmpty, "text fields outside the shared controls: \(fieldsOutsideControls)")
}

/// The Filter keywords' storing action writes the rows' keywords at once, as
/// each edit's `onChange` does on the next update.
@Test
func theFilterKeywordsAreStoredWhenTheyGoAway() throws {
    let source = try ApplicationSource.text(of: "LyricsX/Settings/Controls/FilterKeywordListEditor.swift")
    let store = try ApplicationSource.functionBody(named: "storeEditedKeywords", in: source)
    #expect(
        store.firstMatch(of: /if let (\w+) = keywordList\.keywordsToStore\(over: filter\.lyricsFilterKeys\) \{\s*filter\.lyricsFilterKeys = (\w+)\s*\}/) != nil,
        "storeEditedKeywords() does not store the rows' keywords"
    )
}

/// What the views' `onSettingsWindowClose` hears: the window controller,
/// when its window is about to close, ends editing — so a field's text,
/// a composition in an input method included, reaches its binding — and then
/// posts the notification, which the modifier hears synchronously.
@Test
func closingTheSettingsWindowEndsEditingAndTellsThePages() throws {
    let source = try ApplicationSource.text(of: "LyricsX/Settings/LyricsXSettingsWindowController.swift")

    let windowDidLoad = try ApplicationSource.functionBody(named: "windowDidLoad", in: source)
    #expect(
        windowDidLoad.firstMatch(of: /NotificationCenter\.default\.publisher\(for: NSWindow\.willCloseNotification, object: contentWindow\)\s*\.sink \{[^}]*self\?\.windowWillClose\(\)/) != nil,
        "the controller does not follow its window closing"
    )

    let windowWillClose = try ApplicationSource.functionBody(named: "windowWillClose", in: source)
    let endEditing = try #require(windowWillClose.range(of: "contentWindow.makeFirstResponder(nil)"), "closing the window does not end editing")
    let post = try #require(
        windowWillClose.range(of: "NotificationCenter.default.post(name: Self.willCloseNotification, object: self)"),
        "closing the window does not tell the pages"
    )
    #expect(endEditing.upperBound <= post.lowerBound, "the pages are told before editing ends")

    let onClose = try ApplicationSource.functionBody(named: "onSettingsWindowClose", in: source)
    #expect(
        onClose.contains("SettingsWindowNotificationAction(name: LyricsXSettingsWindowController.willCloseNotification, action: action)"),
        "onSettingsWindowClose does not follow the controller's close notification"
    )
    try expectTheModifierRunsItsActionOnItsNotification(in: source)
}

/// The modifier both window notifications go through hears its notification
/// through a sink, which runs while the notification is posted rather than on
/// a later update, from when the view appears until it goes away; which
/// window's notifications it hears is `pagesHearOnlyTheirOwnSettingsWindow`.
private func expectTheModifierRunsItsActionOnItsNotification(in source: String) throws {
    let modifier = try ApplicationSource.functionBody(named: "body(content: Content)", in: source)
    #expect(modifier.contains("observation.start(name: name, action: action)"), "the modifier does not start observing when the page appears")
    #expect(modifier.contains("observation.stop()"), "the modifier does not stop observing when the page goes away")
    let start = try ApplicationSource.functionBody(named: "start", in: source)
    #expect(
        start.firstMatch(of: /NotificationCenter\.default\.publisher\(for: name\)\s*\.sink \{[\s\S]*action\(\)/) != nil,
        "the modifier does not run its action on its notification"
    )
}

/// Each settings window's notifications reach only the pages in it.
/// Switching styles builds a second controller, and a page of the old window
/// that has not gone away yet would otherwise hear the new window close and
/// store what it showed over what was changed since. The controller posts
/// with itself as the object; the modifier puts a view behind the page that
/// tells it which window the page is in, read when a notification comes in —
/// a page can appear before its window is attached — and runs the action only
/// when the notification's controller owns that window.
@Test
func pagesHearOnlyTheirOwnSettingsWindow() throws {
    let source = try ApplicationSource.text(of: "LyricsX/Settings/LyricsXSettingsWindowController.swift")

    let modifier = try ApplicationSource.functionBody(named: "body(content: Content)", in: source)
    #expect(
        modifier.contains(".background(SettingsWindowAnchor(observation: observation))"),
        "the modifier does not learn which window the page is in"
    )

    let anchor = try ApplicationSource.typeBody(named: "SettingsWindowAnchor", in: source)
    let makeAnchorView = try ApplicationSource.functionBody(named: "makeNSView", in: String(anchor))
    #expect(makeAnchorView.contains("observation.anchorView = anchorView"), "the anchor does not hand its view to the observation")

    let observation = try ApplicationSource.typeBody(named: "SettingsWindowNotificationObservation", in: source)
    #expect(
        observation.firstMatch(of: /weak var anchorView: NSView\?/) != nil,
        "the observation does not keep the anchor's view weakly, to read its window when a notification comes in"
    )
    let start = try ApplicationSource.functionBody(named: "start", in: String(observation))
    #expect(
        start.firstMatch(of: /\.sink \{ \[weak self\] notification in\s*MainActor\.assumeIsolated \{\s*guard let self, self\.isPostedForPageWindow\(notification\) else \{\s*return\s*\}\s*action\(\)/) != nil,
        "the action runs on any settings window's notification, not only on its own window's: \(start)"
    )
    let filter = try ApplicationSource.functionBody(named: "isPostedForPageWindow", in: String(observation))
    #expect(
        filter.firstMatch(of: /guard let pageWindow = anchorView\?\.window,\s*let windowController = notification\.object as\? NSWindowController\s*else \{\s*return false\s*\}\s*return windowController\.window === pageWindow/) != nil,
        "the filter does not compare the notification's controller's window with the page's: \(filter)"
    )
}

/// The window comes back with its pages as they were, so a page on screen
/// when it closed does not appear again; pages hear it through
/// `onSettingsWindowReopen`. The controller notes the close and, when the
/// window is shown again, posts once.
@Test
func showingTheSettingsWindowAgainTellsThePages() throws {
    let source = try ApplicationSource.text(of: "LyricsX/Settings/LyricsXSettingsWindowController.swift")

    let windowWillClose = try ApplicationSource.functionBody(named: "windowWillClose", in: source)
    #expect(windowWillClose.contains("isWindowClosed = true"), "closing the window is not noted")

    let showWindow = try ApplicationSource.functionBody(named: "showWindow", in: source)
    #expect(
        showWindow.firstMatch(of: /super\.showWindow\(sender\)[\s\S]*if isWindowClosed \{\s*isWindowClosed = false\s*NotificationCenter\.default\.post\(name: Self\.didReopenNotification, object: self\)\s*\}/) != nil,
        "showing the window again does not tell the pages once it is shown"
    )

    let onReopen = try ApplicationSource.functionBody(named: "onSettingsWindowReopen", in: source)
    #expect(
        onReopen.contains("SettingsWindowNotificationAction(name: LyricsXSettingsWindowController.didReopenNotification, action: action)"),
        "onSettingsWindowReopen does not follow the controller's reopen notification"
    )
    try expectTheModifierRunsItsActionOnItsNotification(in: source)
}
