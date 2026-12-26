import Foundation
import Testing

// A token can expire while the app runs, so the Apple Music page asks Apple
// Music about it again whenever it comes on screen, as the old pane did on
// every appearance. Closing the settings window keeps its pages, so a page
// that was on screen when the window closed does not appear again when the
// window is shown again; the page checks then too, through
// `onSettingsWindowReopen` (the controller's side is locked by
// `showingTheSettingsWindowAgainTellsThePages`). The page is in the app
// target, so this reads its source.
@Test
func theAppleMusicPageChecksTheTokenWhenItAppearsAndWhenTheWindowComesBack() throws {
    let source = try ApplicationSource.text(of: "LyricsX/Settings/Pages/AppleMusicSettingsPage.swift")
    let form = try ApplicationSource.viewExpression(startingWith: "SettingsForm {", in: source)
    #expect(
        form.modifiers(named: "onAppear").contains { $0.contains("model.checkTokenAgainIfOneIsStored()") },
        "the page does not check the token when it appears"
    )
    #expect(
        form.modifiers(named: "onSettingsWindowReopen").contains { $0.firstMatch(of: /model\.checkTokenAgainIfOneIsStored(?:\(\))?/) != nil },
        "the page does not check the token when the window is shown again"
    )
    let modelSource = try ApplicationSource.text(of: "LyricsX/Settings/Controls/AppleMusicSettingsControls.swift")
    let check = try ApplicationSource.functionBody(named: "checkTokenAgainIfOneIsStored", in: modelSource)
    #expect(check.firstMatch(of: /if LyricsSourceTokenStore\.token\(\.appleMusicMediaUser\) != nil \{\s*checkTokenAgain\(\)\s*\}/) != nil)
}
