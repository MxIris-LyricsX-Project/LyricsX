import Testing
@testable import LyricsXFoundation

struct LyricsSearchPanelOpeningTests {
    @Test func aClosedPanelOpensInTheLayoutTheSettingNowSelects() {
        let opening = LyricsSearchPanelOpening(currentLayout: .split, selectedLayout: .stacked, isWindowVisible: false, isWindowInFullScreen: false, isWindowMiniaturized: false)

        #expect(opening.layoutToInstall == .stacked)
    }

    @Test func aClosedPanelWhoseLayoutIsStillSelectedKeepsItsController() {
        let opening = LyricsSearchPanelOpening(currentLayout: .split, selectedLayout: .split, isWindowVisible: false, isWindowInFullScreen: false, isWindowMiniaturized: false)

        #expect(opening.layoutToInstall == nil)
    }

    @Test func anOpenPanelStillInAnotherLayoutTakesUpTheSelectedOne() {
        let opening = LyricsSearchPanelOpening(currentLayout: .split, selectedLayout: .stacked, isWindowVisible: true, isWindowInFullScreen: false, isWindowMiniaturized: false)

        #expect(opening.layoutToInstall == .stacked)
        // The new layout's controller has no focus to keep.
        #expect(opening.movesFocusToTitleField)
    }

    @Test func aFullScreenPanelInAnotherLayoutKeepsItsControllerAndFocus() {
        let opening = LyricsSearchPanelOpening(currentLayout: .split, selectedLayout: .stacked, isWindowVisible: true, isWindowInFullScreen: true, isWindowMiniaturized: false)

        #expect(opening.layoutToInstall == nil)
        #expect(!opening.movesFocusToTitleField)
    }

    @Test func aPanelInTheDockCountsAsOpenAndKeepsItsFocus() {
        let opening = LyricsSearchPanelOpening(currentLayout: .split, selectedLayout: .split, isWindowVisible: false, isWindowInFullScreen: false, isWindowMiniaturized: true)

        #expect(opening.layoutToInstall == nil)
        #expect(!opening.movesFocusToTitleField)
    }

    @Test func aPanelInTheDockInAnotherLayoutWaitsUntilItComesBack() {
        let opening = LyricsSearchPanelOpening(currentLayout: .split, selectedLayout: .stacked, isWindowVisible: false, isWindowInFullScreen: false, isWindowMiniaturized: true)

        #expect(opening.layoutToInstall == nil)
        #expect(!opening.movesFocusToTitleField)
    }

    @Test func openingAClosedPanelPutsTheCursorInTheTitleField() {
        let opening = LyricsSearchPanelOpening(currentLayout: .stacked, selectedLayout: .stacked, isWindowVisible: false, isWindowInFullScreen: false, isWindowMiniaturized: false)

        #expect(opening.movesFocusToTitleField)
    }

    @Test func showingAnOpenPanelAgainLeavesTheFocusWhereItWas() {
        let opening = LyricsSearchPanelOpening(currentLayout: .stacked, selectedLayout: .stacked, isWindowVisible: true, isWindowInFullScreen: false, isWindowMiniaturized: false)

        #expect(!opening.movesFocusToTitleField)
    }
}
