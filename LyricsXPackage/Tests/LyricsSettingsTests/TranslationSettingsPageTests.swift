import Foundation
import Testing

// System Translation's download prompt can only come from a SwiftUI view's
// `translationTask` in a window, so the Translation page keeps
// `SystemTranslationLanguageDownloaderView` in its view tree for as long as it
// is open. The grouped form makes its rows only while they are on screen: a
// downloader inside a `Section` would leave the tree once that section is
// scrolled away, and "Download…" would then put up nothing. The page is in the
// app target, so this reads its source, comments left out.

@Test
func theDownloaderStaysInTheTranslationPagesViewTree() throws {
    let source = try ApplicationSource.text(of: "LyricsX/Settings/Pages/TranslationSettingsPage.swift")
    #expect(source.matches(of: /SystemTranslationLanguageDownloaderView\(/).count == 1, "the page mounts the downloader other than once")

    // The form's rows, and its background.
    let form = try ApplicationSource.viewExpression(startingWith: "SettingsForm {", in: source)
    let rows = try #require(form.trailingClosures.first)
    #expect(!rows.contains("SystemTranslationLanguageDownloaderView("), "the downloader is among the form's rows")
    let background = try #require(form.modifiers(named: "background").first, "the form has no background")
    #expect(background.contains("SystemTranslationLanguageDownloaderView(downloader:"), "the downloader is not in the form's background")
}

/// "Save and Test" tests the AI connection in a task the page's model keeps.
/// The old pane cancelled it when it went away, which closing the window was
/// too; the page stays when the window closes, so closing it has to cancel
/// the test as well as leaving the page.
@Test
func leavingTheTranslationPageOrClosingTheWindowStopsTheConnectionTest() throws {
    let source = try ApplicationSource.text(of: "LyricsX/Settings/Pages/TranslationSettingsPage.swift")
    let form = try ApplicationSource.viewExpression(startingWith: "SettingsForm {", in: source)
    for modifierName in ["onDisappear", "onSettingsWindowClose"] {
        #expect(
            form.modifiers(named: modifierName).contains { $0.contains("model.stopConnectionTest()") },
            "\(modifierName) does not stop the connection test"
        )
    }
    let modelSource = try ApplicationSource.text(of: "LyricsX/Settings/Controls/TranslationSettingsControls.swift")
    let stop = try ApplicationSource.functionBody(named: "stopConnectionTest", in: modelSource)
    #expect(stop.contains("aiConnectionTestTask?.cancel()"), "stopConnectionTest() does not cancel the test")
}
