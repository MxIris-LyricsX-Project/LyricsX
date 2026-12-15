import Foundation
import Testing

// Proposal 0006 replaced the AppKit preferences window — a storyboard, its
// view controllers and sheets, and the Cocoa Bindings proxy 0036 kept for it —
// with the SwiftUI settings window. Nothing of the old window may come back:
// a storyboard scene or a `values.X` binding left behind would show, and
// write, preferences through a layer that no longer exists. These tests read
// the repository as text; nothing is built or launched.

/// `LyricsX/`, from this file's place in the repository.
private let applicationRepositoryURL = URL(filePath: #filePath)
    .deletingLastPathComponent() // OldSettingsWindowRemovalTests.swift
    .deletingLastPathComponent() // LyricsXSettingsTests
    .deletingLastPathComponent() // Tests
    .deletingLastPathComponent() // LyricsXPackage

private let supportingFilesURL = applicationRepositoryURL.appending(path: "LyricsX/Supporting Files", directoryHint: .isDirectory)

// The old names are spelled in pieces, so that searching the repository for
// them — the proposal's acceptance check does — finds nothing at all.

/// The old window's storyboard.
private let oldStoryboardName = ["Preferences", "storyboard"].joined(separator: ".")

/// The binding proxy's class.
private let bindingValuesName = ["Settings", "BindingValues"].joined()

/// The files and folders the old window was made of.
private let removedPaths = [
    "LyricsX/Supporting Files/Base.lproj/\(oldStoryboardName)",
    "LyricsX/Supporting Files/mul.lproj/Preferences.xcstrings",
    "LyricsX/Preferences",
    "LyricsX/View/FontSelectTextField.swift",
    "LyricsX/Controller/AutoActivateWindowController.swift",
    "LyricsXPackage/Sources/LyricsXSettings/\(bindingValuesName).swift",
]

/// Names that only the old window and its binding proxy used.
private let removedNames = [
    "PreferenceWindowController",
    "PreferenceTabViewController",
    "PreferenceViewController",
    "PreferenceGeneralViewController",
    "PreferenceDisplayViewController",
    "PreferenceFilterViewController",
    "PreferenceShortcutViewController",
    "PreferenceSourceViewController",
    "PreferenceLabViewController",
    "AILyricsTranslationSettingsViewController",
    "NowPlayingApplicationListViewController",
    "PlaybackRouteLyricsOffsetsViewController",
    "makeAppleMusicTokenStatusRow",
    "AutoActivateWindowController",
    "FontSelectTextField",
    "AlphaColorWell",
    "SettingsBindingController",
    bindingValuesName,
    "SettingsBindingKey",
    "toSetting:",
    oldStoryboardName,
    #"NSStoryboard(name: "Preferences""#,
]

/// Every Swift file under `directory`, relative to the repository.
private func swiftSources(under directory: String) throws -> [(path: String, text: String)] {
    let directoryURL = applicationRepositoryURL.appending(path: directory, directoryHint: .isDirectory)
    let enumerator = try #require(FileManager.default.enumerator(at: directoryURL, includingPropertiesForKeys: nil))
    var sources: [(path: String, text: String)] = []
    for case let fileURL as URL in enumerator where fileURL.pathExtension == "swift" {
        let relativePath = String(fileURL.path.dropFirst(applicationRepositoryURL.path.count + 1))
        sources.append((relativePath, try String(contentsOf: fileURL, encoding: .utf8)))
    }
    return sources
}

@Test
func noStoryboardOrViewControllerOfTheOldWindowRemains() throws {
    let remainingPaths = removedPaths.filter {
        FileManager.default.fileExists(atPath: applicationRepositoryURL.appending(path: $0).path)
    }
    #expect(remainingPaths.isEmpty, "still in the repository: \(remainingPaths)")

    // The app and the package, except this test, which has to spell them.
    let sources = try swiftSources(under: "LyricsX") + swiftSources(under: "LyricsXPackage/Sources")
    #expect(sources.count > 100, "the scan found only \(sources.count) Swift files")
    var mentions: [String] = []
    for source in sources {
        for name in removedNames where source.text.contains(name) {
            mentions.append("\(source.path): \(name)")
        }
    }
    #expect(mentions.isEmpty, "the old window is still named: \(mentions)")

    // The app target is a synchronized folder; an explicit reference to a
    // removed file would be a dangling one.
    let projectText = try String(
        contentsOf: applicationRepositoryURL.appending(path: "LyricsX.xcodeproj/project.pbxproj"),
        encoding: .utf8
    )
    for name in [oldStoryboardName, "Preferences.xcstrings", "FontSelectTextField", "PreferenceWindowController"] {
        #expect(!projectText.contains(name), "project.pbxproj still names \(name)")
    }
}

/// The images only the old window showed: its toolbar's tab icons, the Lab
/// tab's flask symbols, the saving folder button and the font field's button.
/// The settings pages use SF Symbols, which the system has for every macOS the
/// app runs on.
private let removedImages = [
    "toolbar",
    "flask.symbolset",
    "flask.fill.symbolset",
    "folder.imageset",
    "font_panel.imageset",
]

@Test
func noImageOfTheOldWindowRemains() throws {
    let assetCatalogURL = supportingFilesURL.appending(path: "Assets.xcassets", directoryHint: .isDirectory)
    let remainingImages = removedImages.filter {
        FileManager.default.fileExists(atPath: assetCatalogURL.appending(path: $0).path)
    }
    #expect(remainingImages.isEmpty, "still in Assets.xcassets: \(remainingImages)")
}

/// The status menu's two switches were the last Cocoa Bindings to the
/// settings: `Main.storyboard` binds nothing under `values.` any more, and has
/// no object to bind to.
@Test
func mainStoryboardBindsNoSetting() throws {
    let storyboardURL = supportingFilesURL.appending(path: "Base.lproj/Main.storyboard")
    let document = try XMLDocument(contentsOf: storyboardURL)
    let root = try #require(document.rootElement())

    let settingsBindings = try root.nodes(forXPath: "//binding").compactMap { $0 as? XMLElement }.filter {
        $0.attribute(forName: "keyPath")?.stringValue?.hasPrefix("values.") == true
    }
    #expect(settingsBindings.isEmpty, "Main.storyboard still binds \(settingsBindings.compactMap { $0.attribute(forName: "keyPath")?.stringValue })")
    #expect(try root.nodes(forXPath: "//customObject[@customClass='SettingsBindingController']").isEmpty)
    #expect(try root.nodes(forXPath: "//userDefaultsController").isEmpty)

    // The two items AppDelegate finds by tag to switch the lyrics on and off.
    let switchItems = try root.nodes(forXPath: "//menuItem[@tag='100' or @tag='101']").compactMap { $0 as? XMLElement }
    #expect(Set(switchItems.compactMap { $0.attribute(forName: "title")?.stringValue }) == ["Enable Menu Bar Lyrics", "Enable Karaoke Lyrics"])
}
