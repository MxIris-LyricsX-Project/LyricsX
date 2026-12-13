import Foundation
import Testing
@testable import LyricsXFoundation

struct LyricsSearchPanelSearchFieldBorderTests {
    private func withUserDefaults(storing storedValue: String?, _ body: (UserDefaults) -> Void) throws {
        let suiteName = "LyricsSearchPanelSearchFieldBorderTests.\(UUID().uuidString)"
        let userDefaults = try #require(UserDefaults(suiteName: suiteName))
        defer { userDefaults.removePersistentDomain(forName: suiteName) }
        if let storedValue {
            // Spelled out: it is what `defaults write` is documented with.
            userDefaults.set(storedValue, forKey: "LyricsSearchPanelSearchFieldBorder")
        }
        body(userDefaults)
    }

    @Test func theSettingIsStoredUnderTheKeyItIsDocumentedWith() {
        #expect(LyricsSearchPanelSearchFieldBorder.userDefaultsKey == "LyricsSearchPanelSearchFieldBorder")
    }

    @Test func withoutTheSettingTheFieldsSitOnTheGlass() throws {
        try withUserDefaults(storing: nil) { userDefaults in
            #expect(LyricsSearchPanelSearchFieldBorder.resolve(from: userDefaults) == .glass)
        }
    }

    @Test func theSettingSetToOutlineSelectsTheOutline() throws {
        try withUserDefaults(storing: "outline") { userDefaults in
            #expect(LyricsSearchPanelSearchFieldBorder.resolve(from: userDefaults) == .outline)
        }
    }

    @Test func anUnknownSettingValueFallsBackToTheGlass() throws {
        try withUserDefaults(storing: "bezel") { userDefaults in
            #expect(LyricsSearchPanelSearchFieldBorder.resolve(from: userDefaults) == .glass)
        }
    }

    @Test(arguments: LyricsSearchPanelSearchFieldBorder.allCases)
    func aBorderTheSettingStoresIsTheOneItSelects(border: LyricsSearchPanelSearchFieldBorder) throws {
        try withUserDefaults(storing: nil) { userDefaults in
            border.store(in: userDefaults)

            #expect(LyricsSearchPanelSearchFieldBorder.resolve(from: userDefaults) == border)
            // Under the documented key, in the spelling `defaults write` takes.
            #expect(userDefaults.string(forKey: "LyricsSearchPanelSearchFieldBorder") == border.rawValue)
        }
    }
}
