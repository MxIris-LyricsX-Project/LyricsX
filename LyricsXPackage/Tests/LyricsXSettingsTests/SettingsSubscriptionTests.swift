import AppKit
import Combine
import Foundation
import LyricsXFoundation
import Testing
import UIFoundationSettings
@testable import LyricsXSettings

// The status menu's two switches, the desktop lyrics view, the lyrics window
// and the Touch Bar used to follow the settings through Cocoa Bindings to the
// proxy 0036 kept for the old settings window. Proposal 0006 removed that
// proxy: they subscribe to the settings snapshot's publishers now, and the
// switches write the setting themselves. Nothing here opens a window or a
// menu; the menu item is never put on screen.

@MainActor
private func makeSettings() -> SettingsAccess {
    SettingsAccess(store: SettingsStore(defaultValue: Settings(), storage: InMemorySettingsStorage(), autoSaveDelay: .seconds(60)))
}

/// Does what choosing the item in an open menu does: sends its action to its
/// target.
@MainActor
private func choose(_ menuItem: NSMenuItem) throws {
    let target = try #require(menuItem.target as? NSObject)
    let action = try #require(menuItem.action)
    _ = target.perform(action, with: menuItem)
}

private func components(of color: NSColor?) -> [CGFloat] {
    guard let converted = color?.usingColorSpace(.sRGB) else { return [] }
    return [converted.redComponent, converted.greenComponent, converted.blueComponent, converted.alphaComponent]
}

// MARK: - The status menu

/// A switch of the status menu: the setting it shows, read from the snapshot
/// and written to the model, as `AppDelegate` wires each.
struct StatusMenuSwitchCase: Sendable, CustomTestStringConvertible {
    let title: String
    let snapshotKeyPath: KeyPath<SettingsSnapshot, Bool> & Sendable
    let settingKeyPath: ReferenceWritableKeyPath<Settings, Bool> & Sendable

    var testDescription: String { title }
}

private let statusMenuSwitchCases = [
    StatusMenuSwitchCase(
        title: "Enable Menu Bar Lyrics",
        snapshotKeyPath: \.menuBar.menuBarLyricsEnabled,
        settingKeyPath: \.menuBar.menuBarLyricsEnabled
    ),
    StatusMenuSwitchCase(
        title: "Enable Karaoke Lyrics",
        snapshotKeyPath: \.desktopLyrics.desktopLyricsEnabled,
        settingKeyPath: \.desktopLyrics.desktopLyricsEnabled
    ),
]

@Test(arguments: statusMenuSwitchCases) @MainActor
func statusMenuTogglesFollowTheModel(_ switchCase: StatusMenuSwitchCase) throws {
    let settings = makeSettings()
    let model = settings.current
    let menuItem = NSMenuItem(title: switchCase.title, action: nil, keyEquivalent: "")
    let menuItemSwitch = MenuItemSwitch(
        menuItem: menuItem,
        isOn: settings.snapshot.publisher(for: switchCase.snapshotKeyPath)
    ) {
        model[keyPath: switchCase.settingKeyPath].toggle()
    }
    defer { withExtendedLifetime(menuItemSwitch) {} }

    // The checkmark shows the setting as it is, then each change made
    // elsewhere — the settings window, a global shortcut.
    #expect(menuItem.state == (model[keyPath: switchCase.settingKeyPath] ? .on : .off))
    model[keyPath: switchCase.settingKeyPath] = false
    #expect(menuItem.state == .off)
    model[keyPath: switchCase.settingKeyPath] = true
    #expect(menuItem.state == .on)

    // Choosing the item writes the setting, which every reader sees.
    #expect(menuItem.target === menuItemSwitch)
    try choose(menuItem)
    #expect(model[keyPath: switchCase.settingKeyPath] == false)
    #expect(settings.snapshot.current[keyPath: switchCase.snapshotKeyPath] == false)
    #expect(menuItem.state == .off)
    try choose(menuItem)
    #expect(model[keyPath: switchCase.settingKeyPath] == true)
    #expect(menuItem.state == .on)
}

/// What `AppDelegate.setUpStatusMenuSwitches` wires for one of the status
/// menu's switches, read from its source.
private struct StatusMenuSwitchWiring: Equatable, CustomStringConvertible {
    /// The setting the checkmark reads from the snapshot.
    var readSetting: String
    /// The setting choosing the item toggles.
    var toggledSetting: String

    var description: String { "reads \(readSetting), toggles \(toggledSetting)" }
}

/// The test above builds its own switches from copied key paths; this one
/// locks the app's: each item `Main.storyboard` tags, found by that tag in
/// `AppDelegate`, gets a `MenuItemSwitch` that reads and toggles the one
/// setting its title names.
@Test
func statusMenuSwitchesAreWiredToTheirSettings() throws {
    let expectedSettings = [
        "Enable Menu Bar Lyrics": "menuBar.menuBarLyricsEnabled",
        "Enable Karaoke Lyrics": "desktopLyrics.desktopLyricsEnabled",
    ]

    // Title → tag, from the storyboard.
    let storyboard = try ApplicationSource.text(of: "LyricsX/Supporting Files/Base.lproj/Main.storyboard")
    var tagsByTitle: [String: Int] = [:]
    for match in storyboard.matches(of: #/<menuItem title="([^"]*)" tag="(\d+)"/#) {
        tagsByTitle[String(match.output.1)] = Int(match.output.2)
    }

    // Tag → `StatusMenuItemTag` case → the item variable → its switch.
    let appDelegateSource = try ApplicationSource.text(of: "LyricsX/Component/AppDelegate.swift")
    var tagNamesByNumber: [Int: String] = [:]
    for match in appDelegateSource.matches(of: #/static let (\w+) = (\d+)/#) {
        tagNamesByNumber[try #require(Int(match.output.2))] = String(match.output.1)
    }
    let setUpBody = try ApplicationSource.functionBody(named: "setUpStatusMenuSwitches", in: appDelegateSource)
    var itemsByTagName: [String: String] = [:]
    for match in setUpBody.matches(of: #/let (\w+) = statusBarMenu\.item\(withTag: StatusMenuItemTag\.(\w+)\)/#) {
        itemsByTagName[String(match.output.2)] = String(match.output.1)
    }
    var wiringByItem: [String: StatusMenuSwitchWiring] = [:]
    let switchPattern = #/MenuItemSwitch\(\s*menuItem: (\w+),\s*isOn: settingsSnapshot\.publisher\(for: \\\.([\w.]+)\)\s*\) \{ \[settings\] in\s*settings\.([\w.]+)\.toggle\(\)\s*\}/#
    for match in setUpBody.matches(of: switchPattern) {
        wiringByItem[String(match.output.1)] = StatusMenuSwitchWiring(readSetting: String(match.output.2), toggledSetting: String(match.output.3))
    }

    for (title, expectedSetting) in expectedSettings {
        let tag = try #require(tagsByTitle[title], "Main.storyboard has no \(title) item")
        let tagName = try #require(tagNamesByNumber[tag], "no StatusMenuItemTag is \(tag), the tag of \(title)")
        let item = try #require(itemsByTagName[tagName], "setUpStatusMenuSwitches does not look up StatusMenuItemTag.\(tagName)")
        let wiring = try #require(wiringByItem[item], "no MenuItemSwitch drives \(item)")
        #expect(
            wiring == StatusMenuSwitchWiring(readSetting: expectedSetting, toggledSetting: expectedSetting),
            "\(title) (tag \(tag)): \(wiring)"
        )
    }
    #expect(wiringByItem.count == expectedSettings.count, "switches: \(wiringByItem)")
}

// MARK: - The desktop lyrics, the lyrics window and the Touch Bar

/// What the desktop lyrics view's and the lyrics window's colours subscribe
/// to: the colour now, then each change, and nothing for an archive that holds
/// no colour, so the view keeps the colour it has.
@Test @MainActor
func karaokeAndLyricsWindowStyleFollowTheModel() throws {
    let settings = makeSettings()
    var receivedColors: [NSColor] = []
    let subscription = settings.snapshot.colorPublisher(for: \.desktopLyrics.desktopLyricsShadowColor)
        .sink { receivedColors.append($0) }
    defer { subscription.cancel() }

    #expect(receivedColors.count == 1)
    #expect(components(of: receivedColors.last) == components(of: Settings.DesktopLyrics.default.desktopLyricsShadowColor.color))

    settings.desktopLyrics.desktopLyricsShadowColor = ArchivedColor(.systemOrange)
    #expect(receivedColors.count == 2)
    #expect(components(of: receivedColors.last) == components(of: .systemOrange))

    let notAColour = try NSKeyedArchiver.archivedData(withRootObject: "text" as NSString, requiringSecureCoding: true)
    settings.desktopLyrics.desktopLyricsShadowColor = ArchivedColor(archivedData: notAColour)
    #expect(receivedColors.count == 2)

    settings.lyricsWindow.lyricsWindowHighlightColor = ArchivedColor(.systemPurple)
    #expect(receivedColors.count == 2, "a change to another colour sends nothing")
}

/// `LyricsX/`, from this file's place in the repository.
private let applicationRepositoryURL = URL(filePath: #filePath)
    .deletingLastPathComponent() // SettingsSubscriptionTests.swift
    .deletingLastPathComponent() // LyricsXSettingsTests
    .deletingLastPathComponent() // Tests
    .deletingLastPathComponent() // LyricsXPackage

/// Each view property that a Cocoa binding used to set from a setting, and the
/// setting its subscription has to read: the setting's key path under the
/// snapshot, the property, and the object the controller assigns it on.
private let formerBindings: [(file: String, setting: String, property: String, object: String)] = [
    ("LyricsX/Controller/KaraokeLyricsController.swift", "desktopLyrics.desktopLyricsColor", "textColor", "lyricsView"),
    ("LyricsX/Controller/KaraokeLyricsController.swift", "desktopLyrics.desktopLyricsProgressColor", "progressColor", "lyricsView"),
    ("LyricsX/Controller/KaraokeLyricsController.swift", "desktopLyrics.desktopLyricsShadowColor", "shadowColor", "lyricsView"),
    ("LyricsX/Controller/KaraokeLyricsController.swift", "desktopLyrics.desktopLyricsBackgroundColor", "backgroundColor", "lyricsView"),
    ("LyricsX/Controller/KaraokeLyricsController.swift", "desktopLyrics.desktopLyricsVerticalMode", "isVertical", "lyricsView"),
    ("LyricsX/Controller/KaraokeLyricsController.swift", "desktopLyrics.desktopLyricsEnableFurigana", "drawFurigana", "lyricsView"),
    ("LyricsX/Controller/KaraokeLyricsController.swift", "desktopLyrics.desktopLyricsUseSourceKana", "useSourceFurigana", "lyricsView"),
    ("LyricsX/Controller/KaraokeLyricsController.swift", "desktopLyrics.desktopLyricsEnableRomajin", "drawRomajin", "lyricsView"),
    ("LyricsX/Controller/KaraokeLyricsController.swift", "desktopLyrics.desktopLyricsDraggable", "isDraggable", "lyricsView"),
    ("LyricsX/LyricsHUD/LyricsHUDViewController.swift", "lyricsWindow.lyricsWindowFontName", "fontName", "lyricsScrollView"),
    ("LyricsX/LyricsHUD/LyricsHUDViewController.swift", "lyricsWindow.lyricsWindowFontSize", "fontSize", "lyricsScrollView"),
    ("LyricsX/LyricsHUD/LyricsHUDViewController.swift", "lyricsWindow.lyricsWindowTextColor", "textColor", "lyricsScrollView"),
    ("LyricsX/LyricsHUD/LyricsHUDViewController.swift", "lyricsWindow.lyricsWindowHighlightColor", "highlightColor", "lyricsScrollView"),
    ("LyricsX/Controller/TouchBarLyricsController.swift", "desktopLyrics.desktopLyricsProgressColor", "progressColor", "lyricsItem"),
]

/// The view code lives in the app target, out of the tests' reach: each
/// former binding has to be a subscription that assigns its setting — through
/// ``SettingsSnapshotReader/colorPublisher(for:)`` for a colour — to the same
/// property and is kept (`.store(in:)`; one that is not is cancelled at once),
/// and the desktop lyrics window hides while they are off. Comments are left
/// out, so a subscription only a comment mentions does not count.
@Test
func everyFormerBindingSubscribesToItsSetting() throws {
    var sources: [String: String] = [:]
    var missingSubscriptions: [String] = []
    for formerBinding in formerBindings {
        if sources[formerBinding.file] == nil {
            sources[formerBinding.file] = ApplicationSource.removingComments(
                from: try String(contentsOf: applicationRepositoryURL.appending(path: formerBinding.file), encoding: .utf8)
            )
        }
        let source = try #require(sources[formerBinding.file])
        let isColor = formerBinding.setting.hasSuffix("Color")
        let publisherName = isColor ? "colorPublisher" : "publisher"
        let subscription = try Regex(
            #"settingsSnapshot\."# + publisherName + #"\(for: \\\."# + NSRegularExpression.escapedPattern(for: formerBinding.setting) + #"\)\s*"#
                + #"(?:\.map \{ CGFloat\(\$0\) \}\s*)?"#
                + #"\.assign\(to: \\\."# + formerBinding.property + #", on: "# + formerBinding.object + #"\)\s*"#
                + #"\.store\(in: &\w+\)"#
        )
        if source.firstMatch(of: subscription) == nil {
            missingSubscriptions.append("\(formerBinding.file): \(formerBinding.setting) → \(formerBinding.object).\(formerBinding.property)")
        }
    }
    #expect(missingSubscriptions.isEmpty, "not subscribed: \(missingSubscriptions)")

    let karaokeSource = try #require(sources["LyricsX/Controller/KaraokeLyricsController.swift"])
    let hiddenWhileOff = try Regex(
        #"settingsSnapshot\.publisher\(for: \\\.desktopLyrics\.desktopLyricsEnabled\)\s*\.sink \{ \[unowned self\] desktopLyricsEnabled in\s*self\.window\?\.contentView\?\.isHidden = !desktopLyricsEnabled\s*\}\s*\.store\(in: &\w+\)"#
    )
    #expect(karaokeSource.firstMatch(of: hiddenWhileOff) != nil, "the desktop lyrics window does not hide when they are switched off")
}
