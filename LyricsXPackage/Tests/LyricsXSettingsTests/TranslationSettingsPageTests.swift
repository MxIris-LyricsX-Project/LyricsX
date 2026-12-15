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
    let source = ApplicationSource.removingComments(
        from: try ApplicationSource.text(of: "LyricsX/Settings/Pages/TranslationSettingsPage.swift")
    )
    #expect(source.matches(of: /SystemTranslationLanguageDownloaderView\(/).count == 1, "the page mounts the downloader other than once")

    // The form with its modifiers, its rows, and its background.
    let form = String(try ApplicationSource.viewExpression(startingWith: "SettingsForm {", in: source))
    let rows = try ApplicationSource.closureBody(startingWith: "SettingsForm {", in: form)
    #expect(!rows.contains("SystemTranslationLanguageDownloaderView("), "the downloader is among the form's rows")
    let modifiers = String(form[rows.endIndex...])
    let background = try ApplicationSource.closureBody(startingWith: ".background {", in: modifiers)
    #expect(background.contains("SystemTranslationLanguageDownloaderView(downloader:"), "the downloader is not in the form's background")
}
