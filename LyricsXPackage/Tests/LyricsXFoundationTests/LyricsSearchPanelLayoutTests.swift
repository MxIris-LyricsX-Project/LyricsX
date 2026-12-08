import Foundation
import Testing
@testable import LyricsXFoundation

struct LyricsSearchPanelLayoutTests {
    private func withUserDefaults(storing storedValue: String?, _ body: (UserDefaults) -> Void) throws {
        let suiteName = "LyricsSearchPanelLayoutTests.\(UUID().uuidString)"
        let userDefaults = try #require(UserDefaults(suiteName: suiteName))
        defer { userDefaults.removePersistentDomain(forName: suiteName) }
        if let storedValue {
            // Spelled out: it is what `defaults write` is documented with.
            userDefaults.set(storedValue, forKey: "LyricsSearchPanelLayout")
        }
        body(userDefaults)
    }

    @Test func theSettingIsStoredUnderTheKeyItIsDocumentedWith() {
        #expect(LyricsSearchPanelLayout.userDefaultsKey == "LyricsSearchPanelLayout")
    }

    @Test func withoutTheSettingThePanelUsesTheSplitLayout() throws {
        try withUserDefaults(storing: nil) { userDefaults in
            #expect(LyricsSearchPanelLayout.resolve(from: userDefaults) == .split)
        }
    }

    @Test func theSettingSetToStackedSelectsTheStackedLayout() throws {
        try withUserDefaults(storing: "stacked") { userDefaults in
            #expect(LyricsSearchPanelLayout.resolve(from: userDefaults) == .stacked)
        }
    }

    @Test func anUnknownSettingValueFallsBackToTheSplitLayout() throws {
        try withUserDefaults(storing: "sideBySide") { userDefaults in
            #expect(LyricsSearchPanelLayout.resolve(from: userDefaults) == .split)
        }
    }

    @Test(arguments: LyricsSearchPanelLayout.allCases)
    func aLayoutTheSettingStoresIsTheOneItSelects(layout: LyricsSearchPanelLayout) throws {
        try withUserDefaults(storing: nil) { userDefaults in
            layout.store(in: userDefaults)

            #expect(LyricsSearchPanelLayout.resolve(from: userDefaults) == layout)
            // Under the documented key, in the spelling `defaults write` takes.
            #expect(userDefaults.string(forKey: "LyricsSearchPanelLayout") == layout.rawValue)
        }
    }
}
