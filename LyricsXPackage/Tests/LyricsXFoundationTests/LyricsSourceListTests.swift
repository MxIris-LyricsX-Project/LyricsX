import Foundation
import Testing
@testable import LyricsXFoundation

// The Lyrics Sources settings page lists every source in the user's priority
// order with a switch on each row. Rows can be dragged only in a ranking mode
// that uses the order; the switches work in every mode. The page writes the
// list's order and switches back to the settings after each change.

@Test
func theListFollowsTheStoredOrderThenAddsTheSourcesItDoesNotName() {
    let list = LyricsSourceList(storedPriorityOrder: ["Kugou", "Retired Source", "NetEase", "Kugou"], disabledSourceIdentifiers: [])

    let unnamedSources = LyricsProviders.ServiceID.allCases.filter { $0 != .kugou && $0 != .netease }
    #expect(list.sources == [.kugou, .netease] + unnamedSources)
    #expect(list.storedPriorityOrder == ["Kugou", "NetEase"] + unnamedSources.map(\.displayName))
}

@Test(arguments: LyricsSourceOrderingMode.allCases)
func dragReorderIsOnlyAvailableInModesUsingSourceOrder(mode: LyricsSourceOrderingMode) {
    let storedPriorityOrder = LyricsProviders.ServiceID.allCases.map(\.displayName)
    var list = LyricsSourceList(storedPriorityOrder: storedPriorityOrder, disabledSourceIdentifiers: [])

    // The first row dropped into the gap above the third.
    let moved = list.moveSources(fromOffsets: IndexSet(integer: 0), toOffset: 2, in: mode)

    switch mode {
    case .qualityOnly:
        #expect(!LyricsSourceList.canReorder(in: mode))
        #expect(!moved)
        #expect(list.storedPriorityOrder == storedPriorityOrder)
    case .sourceFirst, .qualityFirstSourceTieBreak:
        #expect(LyricsSourceList.canReorder(in: mode))
        #expect(moved)
        #expect(Array(list.storedPriorityOrder.prefix(2)) == [storedPriorityOrder[1], storedPriorityOrder[0]])
    }
}

@Test
func aRowDroppedWhereItWasLeavesTheOrderAlone() {
    var list = LyricsSourceList(storedPriorityOrder: [], disabledSourceIdentifiers: [])
    let orderBeforeTheDrag = list.storedPriorityOrder

    let moved = list.moveSources(fromOffsets: IndexSet(integer: 1), toOffset: 2, in: .sourceFirst)

    #expect(!moved)
    #expect(list.storedPriorityOrder == orderBeforeTheDrag)
}

@Test
func switchingARowKeepsWhatANewerBuildSwitchedOff() {
    var list = LyricsSourceList(storedPriorityOrder: [], disabledSourceIdentifiers: ["futureSource"])

    list.setEnabled(false, for: .qq)
    #expect(!list.isEnabled(.qq))
    #expect(list.disabledSourceIdentifiers == ["futureSource", "qq"])

    list.setEnabled(true, for: .qq)
    #expect(list.isEnabled(.qq))
    #expect(list.disabledSourceIdentifiers == ["futureSource"])
}

/// A build from before the ordering modes reads only the old checkbox, so
/// choosing a mode still sets it to the nearest equivalent; and the seeding
/// of the mode from the checkbox (`UserDefaultsMigrator`) reads the two states
/// it has back as the modes that wrote them.
@Test
func orderingModeStillWritesTheLegacyKey() {
    #expect(LyricsSourceOrderingMode.qualityOnly.legacySourcePriorityEnabled == false)
    #expect(LyricsSourceOrderingMode.sourceFirst.legacySourcePriorityEnabled == true)
    #expect(LyricsSourceOrderingMode.qualityFirstSourceTieBreak.legacySourcePriorityEnabled == false)

    for mode in [LyricsSourceOrderingMode.qualityOnly, .sourceFirst] {
        let seededMode: LyricsSourceOrderingMode = mode.legacySourcePriorityEnabled ? .sourceFirst : .qualityOnly
        #expect(seededMode == mode)
    }
}
