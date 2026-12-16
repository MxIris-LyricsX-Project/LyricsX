import Foundation
import Testing

// A settings page's text field stores its text when editing ends, as the old
// window's fields did: on Return, when the field loses focus, when its page
// goes away, and when the settings window closes (rule 7 in
// Documentations/Internal/SettingsWindow.md). Closing the window only orders
// it out and keeps its pages, so a field neither loses focus nor disappears
// then; `LyricsXSettingsWindowController` ends editing and tells the pages
// instead. The pages are in the app target, so these tests read their
// sources.

/// Pages whose text fields store every change as it is typed, so neither
/// Return nor focus loss has anything left to store: the Filter page's keyword
/// list. A change reaches the settings on the page's next update, which a
/// closed window may not get, so leaving the page and closing the window still
/// store what the fields hold.
private let pagesStoringAsTyped: Set<String> = ["FilterSettingsPage.swift"]

/// What stores a field's text: the case of the page's focus state it is
/// focused as (`.token`), or else the model its text is bound to
/// (`globalLyricsOffset` for `$globalLyricsOffset.text`).
private func storedName(ofField field: ApplicationSource.ViewExpression) -> String? {
    if let focusValue = field.modifiers(named: "focused").lazy.compactMap({ $0.firstMatch(of: /equals: (\.\w+)\)/)?.output.1 }).first {
        return String(focusValue)
    }
    return field.text.firstMatch(of: /text: \$(\w+)\./).map { String($0.output.1) }
}

/// Whether `modifier` — `.onDisappear(…)` or `.onSettingsWindowClose(…)` —
/// calls `storePendingEdits`, passed as the action or called in a closure.
private func callsStorePendingEdits(_ modifier: Substring) -> Bool {
    modifier.firstMatch(of: /\(perform: (?:self\.)?storePendingEdits\)|\bstorePendingEdits\(\)/) != nil
}

@Test
func everySettingsTextFieldIsStoredWhenEditingEnds() throws {
    var fields: [String] = []
    var problems: [String] = []
    for path in try ApplicationSource.swiftFiles(in: "LyricsX/Settings/Pages") {
        let page = URL(filePath: path).lastPathComponent
        let source = try ApplicationSource.text(of: path)
        let fieldStarts = source.matches(of: /\b(?:TextField|SecureField)\(/).map(\.range.lowerBound)
        guard !fieldStarts.isEmpty else { continue }

        // Every page's body is a `SettingsForm`; its modifiers reach every
        // view on the page.
        let pageBody = try ApplicationSource.viewExpression(startingWith: "SettingsForm {", in: source)
        let storePendingEdits = try? ApplicationSource.functionBody(named: "storePendingEdits", in: source)
        if storePendingEdits == nil {
            problems.append("\(page): no storePendingEdits()")
        }
        let focusStates = Set(source.matches(of: /@FocusState\s+(?:private\s+)?var\s+(\w+)/).map { String($0.output.1) })

        for (fieldNumber, fieldStart) in fieldStarts.enumerated() {
            let field = try ApplicationSource.viewExpression(at: fieldStart, in: source)
            let fieldName = "\(page) field \(fieldNumber + 1)"
            fields.append(fieldName)
            let reachingModifiers = field.modifiers + (try ApplicationSource.modifiersOnEnclosingViews(of: fieldStart, in: source))
            let pageLevelModifiers = reachingModifiers + pageBody.modifiers

            // Leaving the page, and closing the window: both through
            // `storePendingEdits()`.
            if !pageLevelModifiers.contains(where: { $0.hasPrefix(".onDisappear") && callsStorePendingEdits($0) }) {
                problems.append("\(fieldName): leaving the page does not call storePendingEdits()")
            }
            if !pageLevelModifiers.contains(where: { $0.hasPrefix(".onSettingsWindowClose") && callsStorePendingEdits($0) }) {
                problems.append("\(fieldName): closing the settings window does not call storePendingEdits()")
            }
            if pagesStoringAsTyped.contains(page) {
                continue
            }

            guard let storedName = storedName(ofField: field) else {
                problems.append("\(fieldName): neither a focus case nor a bound model names what stores it")
                continue
            }
            if let storePendingEdits, !storePendingEdits.contains("(\(storedName))"), !storePendingEdits.contains("\(storedName).") {
                problems.append("\(fieldName): storePendingEdits() does not store \(storedName)")
            }

            // Return: the field's own `.onSubmit`, or one on a view around it,
            // storing this field or everything pending.
            let submits = reachingModifiers.filter { $0.firstMatch(of: /^\.onSubmit(?!\w)/) != nil }
            if !submits.contains(where: { $0.contains(storedName) || callsStorePendingEdits($0) }) {
                problems.append("\(fieldName): Return does not store \(storedName)")
            }

            // Focus loss: the field takes part in a focus state, and the page
            // stores when it changes — for a field with a focus state of its
            // own, this field.
            guard let focusBinding = field.modifiers(named: "focused").lazy.compactMap({ $0.firstMatch(of: /^\.focused\((?:self\.)?\$(\w+)/)?.output.1 }).first else {
                problems.append("\(fieldName): no focus state")
                continue
            }
            let focusState = String(focusBinding)
            if !focusStates.contains(focusState) {
                problems.append("\(fieldName): \(focusState) is not a @FocusState")
            }
            let focusChange = try Regex(#"^\.onChange\(of: (?:self\.)?"# + focusState + #"\)"#)
            let focusChanges = pageLevelModifiers.filter { $0.firstMatch(of: focusChange) != nil }
            let isOwnFocusState = !storedName.hasPrefix(".")
            if !focusChanges.contains(where: { !isOwnFocusState || $0.contains(storedName) }) {
                problems.append("\(fieldName): nothing stores \(storedName) when \(focusState) changes")
            }
        }
    }
    #expect(
        Set(fields.map { $0.components(separatedBy: " field ")[0] }).isSuperset(of: [
            "AppleMusicSettingsPage.swift",
            "FilterSettingsPage.swift",
            "GeneralSettingsPage.swift",
            "LyricsSourcesSettingsPage.swift",
            "TranslationSettingsPage.swift",
        ]),
        "the scan found text fields only in \(fields)"
    )
    #expect(fields.count >= 8, "the scan found only \(fields)")
    #expect(problems.isEmpty, "\(problems)")
}

/// The Filter page's `storePendingEdits()` writes the rows' keywords at once,
/// as each edit's `onChange` does on the next update.
@Test
func theFilterPageStoresItsKeywordsWhenItGoesAway() throws {
    let source = try ApplicationSource.text(of: "LyricsX/Settings/Pages/FilterSettingsPage.swift")
    let storePendingEdits = try ApplicationSource.functionBody(named: "storePendingEdits", in: source)
    #expect(
        storePendingEdits.firstMatch(of: /if let (\w+) = keywordList\.keywordsToStore\(over: filter\.lyricsFilterKeys\) \{\s*filter\.lyricsFilterKeys = (\w+)\s*\}/) != nil,
        "storePendingEdits() does not store the rows' keywords"
    )
}

/// What the pages' `onSettingsWindowClose` hears: the window controller,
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
/// a later update, from when the page appears until it goes away.
private func expectTheModifierRunsItsActionOnItsNotification(in source: String) throws {
    let modifier = try ApplicationSource.functionBody(named: "body(content: Content)", in: source)
    #expect(modifier.contains("observation.start(name: name, action: action)"), "the modifier does not start observing when the page appears")
    #expect(modifier.contains("observation.stop()"), "the modifier does not stop observing when the page goes away")
    let start = try ApplicationSource.functionBody(named: "start", in: source)
    #expect(
        start.firstMatch(of: /NotificationCenter\.default\.publisher\(for: name\)\s*\.sink \{[^}]*action\(\)/) != nil,
        "the modifier does not run its action on its notification"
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
