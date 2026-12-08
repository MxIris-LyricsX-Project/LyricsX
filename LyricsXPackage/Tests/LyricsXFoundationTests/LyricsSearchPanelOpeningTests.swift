import Testing
@testable import LyricsXFoundation

struct LyricsSearchPanelOpeningTests {
    @Test func aClosedPanelOpensInTheLayoutTheSwitchNowSelects() {
        let opening = LyricsSearchPanelOpening(currentLayout: .split, selectedLayout: .stacked, isWindowVisible: false, isWindowMiniaturized: false)

        #expect(opening.layoutToInstall == .stacked)
    }

    @Test func aClosedPanelWhoseLayoutIsStillSelectedKeepsItsController() {
        let opening = LyricsSearchPanelOpening(currentLayout: .split, selectedLayout: .split, isWindowVisible: false, isWindowMiniaturized: false)

        #expect(opening.layoutToInstall == nil)
    }

    @Test func anOpenPanelKeepsItsLayoutWhenTheSwitchChanged() {
        let opening = LyricsSearchPanelOpening(currentLayout: .split, selectedLayout: .stacked, isWindowVisible: true, isWindowMiniaturized: false)

        #expect(opening.layoutToInstall == nil)
    }

    @Test func aPanelInTheDockCountsAsOpenAndKeepsItsLayout() {
        let opening = LyricsSearchPanelOpening(currentLayout: .split, selectedLayout: .stacked, isWindowVisible: false, isWindowMiniaturized: true)

        #expect(opening.layoutToInstall == nil)
        #expect(!opening.movesFocusToTitleField)
    }

    @Test func openingAClosedPanelPutsTheCursorInTheTitleField() {
        let opening = LyricsSearchPanelOpening(currentLayout: .stacked, selectedLayout: .stacked, isWindowVisible: false, isWindowMiniaturized: false)

        #expect(opening.movesFocusToTitleField)
    }

    @Test func showingAnOpenPanelAgainLeavesTheFocusWhereItWas() {
        let opening = LyricsSearchPanelOpening(currentLayout: .stacked, selectedLayout: .stacked, isWindowVisible: true, isWindowMiniaturized: false)

        #expect(!opening.movesFocusToTitleField)
    }
}
