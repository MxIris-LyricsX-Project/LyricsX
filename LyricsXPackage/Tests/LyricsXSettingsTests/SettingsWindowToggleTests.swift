import Foundation
import LyricsXSettings
import Testing

// The global shortcut shows the settings window, or closes it while it is on
// screen. A sheet open on the window stores its fields only when it is ended,
// and the close button and ⌘W cannot close the window under it; the shortcut
// must not either, or what is typed in the sheet is lost.

struct SettingsWindowToggleCase: Sendable, CustomTestStringConvertible {
    let isWindowVisible: Bool
    let hasAttachedSheet: Bool
    let action: SettingsWindowToggle.Action

    var testDescription: String {
        "\(isWindowVisible ? "on screen" : "closed")\(hasAttachedSheet ? ", with a sheet" : "")"
    }
}

@Test(arguments: [
    SettingsWindowToggleCase(isWindowVisible: false, hasAttachedSheet: false, action: .show),
    SettingsWindowToggleCase(isWindowVisible: true, hasAttachedSheet: false, action: .close),
    SettingsWindowToggleCase(isWindowVisible: true, hasAttachedSheet: true, action: .show),
    SettingsWindowToggleCase(isWindowVisible: false, hasAttachedSheet: true, action: .show),
])
func theShortcutClosesTheWindowOnlyWithoutASheet(_ toggleCase: SettingsWindowToggleCase) {
    #expect(
        SettingsWindowToggle.action(isWindowVisible: toggleCase.isWindowVisible, hasAttachedSheet: toggleCase.hasAttachedSheet)
            == toggleCase.action
    )
}

/// `AppDelegate` and the window controller are in the app target, so this
/// reads their sources: the shortcut goes through the controller's
/// `toggle()`, which asks the rule above about its own window.
@Test
func theShortcutTogglesTheWindowThroughTheRule() throws {
    let appDelegateSource = try ApplicationSource.text(of: "LyricsX/Component/AppDelegate.swift")
    let toggleSettings = try ApplicationSource.functionBody(named: "toggleSettings", in: appDelegateSource)
    #expect(
        toggleSettings.trimmingCharacters(in: .whitespacesAndNewlines) == "settingsWindowController.toggle()",
        "toggleSettings(_:) does more than ask the controller to toggle: \(toggleSettings)"
    )
    #expect(appDelegateSource.firstMatch(of: /settingsWindowController\.close\(\)/) == nil, "AppDelegate closes the settings window itself")

    let controllerSource = try ApplicationSource.text(of: "LyricsX/Settings/LyricsXSettingsWindowController.swift")
    let toggle = try ApplicationSource.functionBody(named: "toggle", in: controllerSource)
    let rule = #/switch SettingsWindowToggle\.action\(\s*isWindowVisible: window\?\.isVisible \?\? false,\s*hasAttachedSheet: window\?\.attachedSheet != nil\s*\) \{\s*case \.close:\s*close\(\)\s*case \.show:\s*showWindow\(nil\)\s*\}/#
    #expect(toggle.firstMatch(of: rule) != nil, "toggle() does not do what the rule says for its window: \(toggle)")
}
