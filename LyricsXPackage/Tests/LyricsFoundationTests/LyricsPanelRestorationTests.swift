import LyricsPolicies
import Testing

@Suite("LyricsPanelRestoration")
struct LyricsPanelRestorationTests {
    @Test("a panel that was open comes back in front when the user opens the app")
    func openedByTheUser() {
        #expect(LyricsPanelRestoration(wasPanelOpen: true, isLaunchedByHelper: false) == .restore)
    }

    @Test("a panel that was open comes back behind the player that had the helper open the app")
    func openedByTheHelper() {
        #expect(LyricsPanelRestoration(wasPanelOpen: true, isLaunchedByHelper: true) == .restoreInBackground)
    }

    @Test("a panel that was closed stays closed, whoever opens the app", arguments: [true, false])
    func closedPanel(isLaunchedByHelper: Bool) {
        #expect(LyricsPanelRestoration(wasPanelOpen: false, isLaunchedByHelper: isLaunchedByHelper) == .none)
    }
}
