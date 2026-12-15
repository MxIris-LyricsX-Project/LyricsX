import Foundation
import Testing

// A settings page's text field stores its text when editing ends, as the old
// window's fields did: on Return, when the field loses focus, when its page
// goes away, and when the settings window closes (rule 7 in
// Documentations/Internal/SettingsWindow.md). Closing the window only orders
// it out and keeps its pages, so a field neither loses focus nor disappears
// then; `LyricsXSettingsWindowController` ends editing and tells the pages
// instead. The pages are in the app target, so these tests read their
// sources, comments left out.

/// Pages whose text fields store every change as it is typed, so nothing is
/// pending when editing ends: the Filter page's keyword list.
private let pagesStoringAsTyped: Set<String> = ["FilterSettingsPage.swift"]

@Test
func everySettingsTextFieldIsStoredWhenEditingEnds() throws {
    var pagesWithTextFields: [String] = []
    var problems: [String] = []
    for path in try ApplicationSource.swiftFiles(in: "LyricsX/Settings/Pages") {
        let name = URL(filePath: path).lastPathComponent
        let source = ApplicationSource.removingComments(from: try ApplicationSource.text(of: path))
        let textFieldCount = source.matches(of: /\b(?:TextField|SecureField)\(/).count
        guard textFieldCount > 0, !pagesStoringAsTyped.contains(name) else { continue }
        pagesWithTextFields.append(name)

        // Return.
        if source.matches(of: /\.onSubmit(?!\w)/).count < textFieldCount {
            problems.append("\(name): a text field does not store on Return")
        }
        // Focus loss: every field takes part in a focus state the page
        // follows.
        if source.matches(of: /\.focused\(\$/).count < textFieldCount {
            problems.append("\(name): a text field has no focus state")
        }
        for focusState in source.matches(of: /@FocusState\s+private var (\w+)/) {
            if source.firstMatch(of: try Regex(#"\.onChange\(of: "# + focusState.output.1 + #"\)"#)) == nil {
                problems.append("\(name): nothing stores when \(focusState.output.1) changes")
            }
        }
        // Leaving the page, and closing the window: both through one function.
        if source.firstMatch(of: /func storePendingEdits\(\)/) == nil {
            problems.append("\(name): no storePendingEdits()")
        }
        if source.firstMatch(of: /\.onDisappear\s*(?:\(perform: storePendingEdits\)|\{[^}]*\bstorePendingEdits\(\))/) == nil {
            problems.append("\(name): leaving the page does not call storePendingEdits()")
        }
        if source.firstMatch(of: /\.onSettingsWindowClose\(perform: storePendingEdits\)/) == nil {
            problems.append("\(name): closing the settings window does not call storePendingEdits()")
        }
    }
    #expect(
        Set(pagesWithTextFields).isSuperset(of: [
            "AppleMusicSettingsPage.swift",
            "GeneralSettingsPage.swift",
            "LyricsSourcesSettingsPage.swift",
            "TranslationSettingsPage.swift",
        ]),
        "the scan found text fields only in \(pagesWithTextFields)"
    )
    #expect(problems.isEmpty, "\(problems)")
}

/// What the pages' `onSettingsWindowClose` hears: the window controller,
/// when its window is about to close, ends editing — so a field's text,
/// a composition in an input method included, reaches its binding — and then
/// posts the notification, which the modifier hears synchronously.
@Test
func closingTheSettingsWindowEndsEditingAndTellsThePages() throws {
    let source = ApplicationSource.removingComments(
        from: try ApplicationSource.text(of: "LyricsX/Settings/LyricsXSettingsWindowController.swift")
    )

    let windowDidLoad = try ApplicationSource.functionBody(named: "windowDidLoad()", in: source)
    #expect(
        windowDidLoad.firstMatch(of: /NotificationCenter\.default\.publisher\(for: NSWindow\.willCloseNotification, object: contentWindow\)\s*\.sink \{[^}]*self\?\.windowWillClose\(\)/) != nil,
        "the controller does not follow its window closing"
    )

    let windowWillClose = try ApplicationSource.functionBody(named: "windowWillClose()", in: source)
    let endEditing = try #require(windowWillClose.range(of: "contentWindow.makeFirstResponder(nil)"), "closing the window does not end editing")
    let post = try #require(
        windowWillClose.range(of: "NotificationCenter.default.post(name: Self.willCloseNotification, object: self)"),
        "closing the window does not tell the pages"
    )
    #expect(endEditing.upperBound <= post.lowerBound, "the pages are told before editing ends")

    // The modifier hears the same notification through a sink, which runs
    // while the notification is posted rather than on a later update.
    let modifier = try ApplicationSource.functionBody(named: "body(content: Content)", in: source)
    #expect(modifier.contains("observation.start(action)"), "the modifier does not start observing when the page appears")
    let start = try ApplicationSource.functionBody(named: "start(_ action:", in: source)
    #expect(
        start.firstMatch(of: /NotificationCenter\.default\.publisher\(for: LyricsXSettingsWindowController\.willCloseNotification\)\s*\.sink \{[^}]*action\(\)/) != nil,
        "the modifier does not run its action on the controller's notification"
    )
}
