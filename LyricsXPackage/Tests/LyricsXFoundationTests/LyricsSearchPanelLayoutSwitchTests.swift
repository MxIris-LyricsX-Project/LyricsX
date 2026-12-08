import Testing
@testable import LyricsXFoundation

struct LyricsSearchPanelLayoutSwitchTests {
    @Test func aPanelInAnotherLayoutIsRebuiltInTheSelectedOne() {
        let layoutSwitch = LyricsSearchPanelLayoutSwitch(currentLayout: .split, selectedLayout: .stacked, isWindowInFullScreen: false, isWindowMiniaturized: false)

        #expect(layoutSwitch.layoutToInstall == .stacked)
    }

    @Test func aPanelAlreadyInTheSelectedLayoutIsLeftAlone() {
        let layoutSwitch = LyricsSearchPanelLayoutSwitch(currentLayout: .stacked, selectedLayout: .stacked, isWindowInFullScreen: false, isWindowMiniaturized: false)

        #expect(layoutSwitch.layoutToInstall == nil)
    }

    @Test func aFullScreenPanelWaitsUntilItLeavesFullScreen() {
        let layoutSwitch = LyricsSearchPanelLayoutSwitch(currentLayout: .split, selectedLayout: .stacked, isWindowInFullScreen: true, isWindowMiniaturized: false)

        #expect(layoutSwitch.layoutToInstall == nil)
    }

    @Test func aPanelInTheDockWaitsUntilItComesBack() {
        let layoutSwitch = LyricsSearchPanelLayoutSwitch(currentLayout: .stacked, selectedLayout: .split, isWindowInFullScreen: false, isWindowMiniaturized: true)

        #expect(layoutSwitch.layoutToInstall == nil)
    }
}
