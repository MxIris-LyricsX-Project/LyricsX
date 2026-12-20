import Foundation
import LyricsFoundation
import Testing

// The Search Lyrics panel's layout stays in `UserDefaults` under
// `LyricsSearchPanelLayout`, where the panel reads it and where
// `defaults write` sets it, rather than moving into `Settings`. The Lab page
// lays out `SearchLyricsPanelLayoutPicker`, which writes it through
// `SearchLyricsPanelLayoutChoice`; both are in the app target, so this reads
// their source for the store it writes to, then runs that same write against
// a defaults domain of the test's own.

@Test(arguments: LyricsSearchPanelLayout.allCases)
func searchPanelLayoutStillWritesUserDefaults(layout: LyricsSearchPanelLayout) throws {
    let pageSource = try ApplicationSource.text(of: "LyricsX/Settings/Pages/LabSettingsPage.swift")
    #expect(
        pageSource.firstMatch(of: /SearchLyricsPanelLayoutPicker \{\s*Text\("Search Lyrics layout:"\)\s*\}/) != nil,
        "the Lab page does not lay out the layout menu"
    )
    let controlSource = try ApplicationSource.text(of: "LyricsX/Settings/Controls/SearchLyricsPanelLayoutPicker.swift")
    let choose = try ApplicationSource.functionBody(named: "choose(_ layout: LyricsSearchPanelLayout)", in: controlSource)
    #expect(choose.contains("layout.store(in: defaults)"), "choosing a layout does not store it in defaults")
    #expect(controlSource.contains("Picker(selection: searchLyricsPanelLayoutSelection)"))
    #expect(controlSource.contains("searchLyricsPanelLayout.choose(layout)"), "the picker does not choose through SearchLyricsPanelLayoutChoice")

    // `defaults` is the standard domain, the one the panel reads.
    let runtimeSource = try ApplicationSource.text(of: "LyricsXPackage/Sources/LyricsAppCore/Runtime/LyricsAppRuntime.swift")
    #expect(runtimeSource.contains("let defaults = UserDefaults.standard"))
    let panelSource = try ApplicationSource.text(of: "LyricsX/Search/SearchLyricsWindowController.swift")
    #expect(panelSource.contains("LyricsSearchPanelLayout.resolve(from: .standard)"), "the panel does not read the layout from the standard domain")

    // What `choose` does, on a domain the test removes afterwards.
    let suiteName = "LabSettingsPageTests.\(UUID().uuidString)"
    let userDefaults = try #require(UserDefaults(suiteName: suiteName))
    defer { userDefaults.removePersistentDomain(forName: suiteName) }
    layout.store(in: userDefaults)
    #expect(LyricsSearchPanelLayout.resolve(from: userDefaults) == layout)
    #expect(userDefaults.string(forKey: "LyricsSearchPanelLayout") == layout.rawValue)
}
