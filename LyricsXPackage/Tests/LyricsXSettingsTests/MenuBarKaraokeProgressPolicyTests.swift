import AppKit
import Foundation
import LyricsXSettings
import SwiftUI
import Testing

// The Menu Bar page's karaoke progress row: a switch, a colour picker and
// "Use Accent Color". The progress needs macOS 26, where the menu bar's lyric
// line became MenuBarMarqueeLabel; below it the whole row is off-limits. The
// colour is optional: none follows the system accent colour, which the picker
// then shows, and "Use Accent Color" goes back to none.

private let pickedColor = NSColor(srgbRed: 0.9, green: 0.2, blue: 0.1, alpha: 1)

/// A fixed colour standing in for the accent colour, which the user can change.
private let accentColor = NSColor(srgbRed: 0, green: 0.48, blue: 1, alpha: 1)

private func menuBarSettings(progressEnabled: Bool, customColor: NSColor?) -> LyricsXSettings.Settings.MenuBar {
    var menuBar = LyricsXSettings.Settings.MenuBar()
    menuBar.menuBarKaraokeProgressEnabled = progressEnabled
    menuBar.menuBarKaraokeProgressColor = customColor.map { customColor in ArchivedColor(customColor) }
    return menuBar
}

/// Holds the stored colour the binding under test reads and writes, the way
/// the settings model holds it for the page.
private final class OptionalArchivedColorStorage: @unchecked Sendable {
    var archivedColor: ArchivedColor?

    init(_ archivedColor: ArchivedColor?) {
        self.archivedColor = archivedColor
    }

    var binding: Binding<ArchivedColor?> {
        Binding(get: { self.archivedColor }, set: { self.archivedColor = $0 })
    }
}

@Test(arguments: [false, true], [false, true])
func karaokeProgressRowIsDisabledBelowMacOS26(progressEnabled: Bool, hasCustomColor: Bool) {
    let menuBar = menuBarSettings(progressEnabled: progressEnabled, customColor: hasCustomColor ? pickedColor : nil)

    let controlStates = MenuBarKaraokeProgressPolicy.controlStates(for: menuBar, isAvailable: false)

    #expect(controlStates == MenuBarKaraokeProgressControlStates(
        isProgressToggleEnabled: false,
        isColorPickerEnabled: false,
        isUseAccentColorEnabled: false
    ))
}

@Test
func theGateFollowsTheSystemVersion() {
    let isMacOS26OrLater = ProcessInfo.processInfo.isOperatingSystemAtLeast(
        OperatingSystemVersion(majorVersion: 26, minorVersion: 0, patchVersion: 0)
    )

    #expect(MenuBarKaraokeProgressPolicy.isAvailableOnThisSystem == isMacOS26OrLater)
}

@Test
func fromMacOS26TheColourFollowsTheSwitch() {
    let switchedOff = MenuBarKaraokeProgressPolicy.controlStates(
        for: menuBarSettings(progressEnabled: false, customColor: pickedColor),
        isAvailable: true
    )
    #expect(switchedOff == MenuBarKaraokeProgressControlStates(
        isProgressToggleEnabled: true,
        isColorPickerEnabled: false,
        isUseAccentColorEnabled: false
    ))

    let switchedOn = MenuBarKaraokeProgressPolicy.controlStates(
        for: menuBarSettings(progressEnabled: true, customColor: pickedColor),
        isAvailable: true
    )
    #expect(switchedOn == MenuBarKaraokeProgressControlStates(
        isProgressToggleEnabled: true,
        isColorPickerEnabled: true,
        isUseAccentColorEnabled: true
    ))
}

@Test
func useAccentColorIsOffWhileTheAccentColourIsInUse() {
    let controlStates = MenuBarKaraokeProgressPolicy.controlStates(
        for: menuBarSettings(progressEnabled: true, customColor: nil),
        isAvailable: true
    )

    #expect(controlStates.isColorPickerEnabled)
    #expect(controlStates.isUseAccentColorEnabled == false)
}

@Test
func useAccentColorClearsTheCustomColour() {
    var menuBar = menuBarSettings(progressEnabled: true, customColor: pickedColor)

    MenuBarKaraokeProgressPolicy.useAccentColor(in: &menuBar)

    #expect(menuBar.menuBarKaraokeProgressColor == nil)
    // Only the colour: the switch stays as it was.
    #expect(menuBar == menuBarSettings(progressEnabled: true, customColor: nil))
    #expect(MenuBarKaraokeProgressPolicy.controlStates(for: menuBar, isAvailable: true).isUseAccentColorEnabled == false)
}

@Test
func withoutACustomColourThePickerShowsTheFallback() {
    let storage = OptionalArchivedColorStorage(nil)

    let shownColor = NSColor(storage.binding.color(fallback: accentColor).wrappedValue)

    #expect(shownColor == accentColor)
}

@Test
func pickingAColourStoresIt() throws {
    let storage = OptionalArchivedColorStorage(nil)

    storage.binding.color(fallback: accentColor).wrappedValue = Color(nsColor: pickedColor)

    let storedColor = try #require(storage.archivedColor?.color)
    #expect(storedColor == pickedColor)
}

/// A colour picker writes back the colour it shows, for instance when "Use
/// Accent Color" changes it while the colour panel is open; while there is no
/// custom colour, that must not turn the accent colour into one.
@Test
func thePickerWritingBackTheFallbackKeepsTheAccentColour() {
    let storage = OptionalArchivedColorStorage(nil)
    let colorBinding = storage.binding.color(fallback: accentColor)

    colorBinding.wrappedValue = colorBinding.wrappedValue

    #expect(storage.archivedColor == nil)
}

/// The colour panel sends a colour it made, not the one it was given.
@Test
func theFallbackComingBackInAnotherColourSpaceKeepsTheAccentColour() throws {
    let storage = OptionalArchivedColorStorage(nil)
    let accentColorInAnotherColorSpace = try #require(accentColor.usingColorSpace(.genericRGB))

    storage.binding.color(fallback: accentColor).wrappedValue = Color(nsColor: accentColorInAnotherColorSpace)

    #expect(storage.archivedColor == nil)
}

@Test
func aCustomColourRoundTripsUnchanged() throws {
    let storage = OptionalArchivedColorStorage(ArchivedColor(pickedColor))
    let colorBinding = storage.binding.color(fallback: accentColor)

    colorBinding.wrappedValue = colorBinding.wrappedValue

    let storedColor = try #require(storage.archivedColor?.color)
    #expect(storedColor == pickedColor)
}
