import Foundation
import LyricsXSettings
import Testing

// The Lyrics Window page's switch for the Apple Music-style window. The
// window is built on macOS 15 API; below it the switch stays on the page,
// off-limits, and says why.

@Test
func appleMusicWindowToggleIsDisabledBelowMacOS15() {
    #expect(AppleMusicLyricsWindowSwitchPolicy.switchState(isAvailable: false) == AppleMusicLyricsWindowSwitchState(
        isToggleEnabled: false,
        showsSystemRequirement: true
    ))
}

@Test
func appleMusicWindowToggleIsEnabledFromMacOS15() {
    #expect(AppleMusicLyricsWindowSwitchPolicy.switchState(isAvailable: true) == AppleMusicLyricsWindowSwitchState(
        isToggleEnabled: true,
        showsSystemRequirement: false
    ))
}

@Test
func theAppleMusicWindowGateFollowsTheSystemVersion() {
    let isMacOS15OrLater = ProcessInfo.processInfo.isOperatingSystemAtLeast(
        OperatingSystemVersion(majorVersion: 15, minorVersion: 0, patchVersion: 0)
    )

    #expect(AppleMusicLyricsWindowSwitchPolicy.isAvailableOnThisSystem == isMacOS15OrLater)
}

/// The page is in the app target: it has to take the switch's state from the
/// policy, for this system, and show both parts of it on the switch itself —
/// the note in the switch's label, `.disabled` among the switch's own
/// modifiers rather than on a control beside it. Comments are left out.
@Test
func theLyricsWindowPageShowsTheSwitchThePolicyGives() throws {
    let source = try ApplicationSource.text(of: "LyricsX/Settings/Pages/LyricsWindowSettingsPage.swift")

    let state = #/static let (\w+) = AppleMusicLyricsWindowSwitchPolicy\.switchState\(\s*isAvailable: AppleMusicLyricsWindowSwitchPolicy\.isAvailableOnThisSystem\s*\)/#
    let stateName = try #require(source.firstMatch(of: state)?.output.1, "the page does not ask the policy for this system's switch")
    let toggle = try ApplicationSource.viewExpression(
        startingWith: "Toggle(isOn: $lyricsWindow.useAppleMusicLyricsWindow)",
        in: source
    )
    #expect(
        toggle.trailingClosures.first?.contains("if Self.\(stateName).showsSystemRequirement {") == true,
        "the switch's label does not say it needs macOS 15"
    )
    #expect(
        toggle.modifiers(named: "disabled") == [".disabled(!Self.\(stateName).isToggleEnabled)"],
        "the switch itself is not disabled where the policy says"
    )
}
