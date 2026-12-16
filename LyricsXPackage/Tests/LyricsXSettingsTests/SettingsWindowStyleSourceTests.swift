import Foundation
import Testing

// The settings window's style is read once, when UIFoundation builds the
// window, so switching styles means building the window again. `AppDelegate`
// and the window controller live in the app target, which has no tests, so
// these read their sources: the rebuild follows the setting, keeps a window
// that was open on screen on the page holding the same settings, and the
// Debug launch argument picks the style of the window built at launch only.

private func appDelegateSource() throws -> String {
    try ApplicationSource.text(of: "LyricsX/Component/AppDelegate.swift")
}

private func windowControllerSource() throws -> String {
    try ApplicationSource.text(of: "LyricsX/Settings/LyricsXSettingsWindowController.swift")
}

/// The positions of `patterns` in `text`, in order; a pattern missing from
/// it is recorded as an issue.
private func positions(of patterns: [String], in text: Substring) -> [String.Index] {
    patterns.compactMap { pattern in
        let range = text.range(of: pattern)
        #expect(range != nil, "no \(pattern) in \(text)")
        return range?.lowerBound
    }
}

@Test
func appDelegateRebuildsTheSettingsWindowWhenTheStyleChanges() throws {
    let source = try appDelegateSource()

    // At launch it subscribes to the style's changes, and rebuilds on the
    // next turn of the main queue with the style it was sent.
    let launchBody = try ApplicationSource.functionBody(named: "applicationDidFinishLaunching", in: source)
    let subscription = #/settingsSnapshot\.settingsWindowStyleChanges\s*\.sink \{ \[weak self\] (\w+) in\s*DispatchQueue\.main\.async \{\s*self\?\.rebuildSettingsWindow\(style: (\w+)\)\s*\}\s*\}\s*\.store\(in: &settingsObservations\)/#
    let match = try #require(launchBody.firstMatch(of: subscription), "applicationDidFinishLaunching does not rebuild the window on settingsWindowStyleChanges in a later turn of the main queue")
    #expect(match.output.1 == match.output.2, "the window is rebuilt in a style other than the one sent")

    // The rebuild: the page on screen is read, the old window closed (which
    // ends editing, so the pages store what is typed), a controller built in
    // the new style, and a window that was on screen opened again on that
    // page. A window never loaded is not loaded just to be closed.
    let rebuild = try ApplicationSource.functionBody(named: "rebuildSettingsWindow", in: source)
    let order = positions(of: [
        "let previousController = settingsWindowController",
        "guard previousController.style != style else { return }",
        "let page = previousController.currentPage",
        "let wasOnScreen = previousController.isWindowLoaded && previousController.window?.isVisible == true",
        "if previousController.isWindowLoaded {\n            previousController.close()\n        }",
        "settingsWindowController = LyricsXSettingsWindowController(style: style)",
        "if wasOnScreen {\n            settingsWindowController.show(page: page)\n        }",
    ], in: rebuild)
    #expect(order.count == 7 && order == order.sorted(), "the rebuild does its steps out of order: \(rebuild)")
    #expect(source.matches(of: /LyricsXSettingsWindowController\(/).count == 2, "a settings window is built somewhere other than at launch and in the rebuild")

    // The controller builds the pages of its style, and opens a page of the
    // sidebar style on the classic pane holding it, and back.
    let controller = try windowControllerSource()
    let initializer = try #require(try ApplicationSource.initializerBodies(ofType: "LyricsXSettingsWindowController", in: controller).first)
    #expect(initializer.firstMatch(of: /case \.sidebar:\s*Self\.makeSidebarPages\(\)\s*case \.toolbar:\s*Self\.makeClassicPanes\(\)/) != nil, "init(style:) does not build the pages of its style")
    #expect(initializer.contains("configuration: Self.configuration(for: style)"))
    let show = try ApplicationSource.functionBody(named: "show(page:", in: controller)
    #expect(show.contains("navigator.navigate(to: SettingsWindowPageMapping.classicPane(holding: page).rawValue)"))
    #expect(controller.contains(".map(SettingsWindowPageMapping.sidebarPage(for:))"), "currentPage does not lead a classic pane back to its sidebar page")
}

@Test
func debugLaunchArgumentPicksTheStyle() throws {
    let source = try appDelegateSource()

    // The window built at launch takes its style from here; only a rebuild
    // builds another, in the style the setting changed to.
    #expect(source.contains("lazy var settingsWindowController = LyricsXSettingsWindowController(style: settingsWindowStyleAtLaunch())"))

    // In Debug builds the argument, when it names a style, wins over the
    // setting; otherwise the stored style is used.
    let styleAtLaunch = try ApplicationSource.functionBody(named: "settingsWindowStyleAtLaunch", in: source)
    let debugBranch = try #require(
        styleAtLaunch.firstMatch(of: /#if DEBUG\s+if let (\w+) = UserDefaults\.standard\.string\(forKey: "LyricsXSettingsWindowStyle"\) \{\s*if let (\w+) = SettingsWindowStyle\(rawValue: (\w+)\) \{\s*return (\w+)\s*\}/),
        "settingsWindowStyleAtLaunch does not read -LyricsXSettingsWindowStyle in Debug builds only"
    )
    #expect(debugBranch.output.1 == debugBranch.output.3 && debugBranch.output.2 == debugBranch.output.4)
    let endOfDebugBranch = try #require(styleAtLaunch.range(of: "#endif"))
    #expect(debugBranch.range.upperBound < endOfDebugBranch.lowerBound)
    #expect(
        styleAtLaunch[endOfDebugBranch.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
            == "return settingsSnapshot.current.general.settingsWindowStyle",
        "without the argument the window is not built in the stored style"
    )

    // The argument picks the style for this launch only: nothing writes it
    // into the setting.
    #expect(source.firstMatch(of: /settings\.general\.settingsWindowStyle\s*=/) == nil, "AppDelegate writes the window style setting")
    #expect(source.matches(of: /"LyricsXSettingsWindowStyle"/).count == 1)

    // `-LyricsXOpenSettingsPage` takes the ids of both styles' pages.
    let openPage = try ApplicationSource.functionBody(named: "openSettingsPageNamedAtLaunch", in: source)
    #expect(openPage.firstMatch(of: /guard let (\w+) = SettingsWindowPageMapping\.page\(named: (\w+)\) else/) != nil, "-LyricsXOpenSettingsPage does not take the classic panes' ids")
}
