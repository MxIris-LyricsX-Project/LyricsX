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

// MARK: - Both styles show the same settings

/// What a layout shows, read from the files of one style: every settings
/// field it binds (`$general.strictSearchEnabled`, through the file's
/// `@Setting` declarations, as `general.strictSearchEnabled`), every shared
/// control from `Controls/` that holds settings of its own, told apart by the
/// key path or token it is made with, and the login item switch. A control
/// that is handed a binding (`RadioButton`, `FontPickerButton`) shows the
/// field bound at the call, which the first rule already counts.
///
/// Two things this scan cannot see:
/// - A setting a layout shows without a `$branch.field` binding — through a
///   `Binding(get:set:)` it builds itself, or read-only, as `branch.field` in
///   a label — is not counted, so a style that shows a setting only that way
///   looks as if it did not show it at all.
/// - A shared control is told apart only by its name and its first argument,
///   so a setting that one look of a control shows and its other look leaves
///   out (`FontPickerButton`'s `.button` and `.field`, for one) goes
///   unnoticed. Each `Classic*PaneTests` suite covers part of this by
///   pinning its pane's controls and their arguments.
private func settingsShown(inFilesUnder directory: String) throws -> [String: Set<String>] {
    var settingsControls: Set<String> = []
    for path in try ApplicationSource.swiftFiles(in: "LyricsX/Settings/Controls") {
        let controls = try ApplicationSource.text(of: path)
        for declaration in controls.matches(of: /\bstruct\s+(\w+)/) {
            let name = String(declaration.output.1)
            if !(try ApplicationSource.typeBody(named: name, in: controls)).contains("@Binding") {
                settingsControls.insert(name)
            }
        }
    }

    var shown: [String: Set<String>] = [:]
    for path in try ApplicationSource.swiftFiles(in: directory) {
        let layout = try ApplicationSource.text(of: path)
        let fileName = URL(filePath: path).lastPathComponent
        var settingKeyPaths: [String: String] = [:]
        for declaration in layout.matches(of: /@Setting\(\\\.([\w.]+)\)\s*(?:private\s+)?var\s+(\w+)/) {
            settingKeyPaths[String(declaration.output.2)] = String(declaration.output.1)
        }
        for binding in layout.matches(of: /\$(\w+)((?:\.\w+)*)/) {
            guard let keyPath = settingKeyPaths[String(binding.output.1)] else { continue }
            // The branch and the field; `.color` and the like are views of it.
            let field = (keyPath + binding.output.2).split(separator: ".").prefix(2).joined(separator: ".")
            shown["setting \(field)", default: []].insert(fileName)
        }
        for control in settingsControls {
            // Simple word boundaries: Unicode's take
            // `TranslationSettingsControls.DisplayLanguageField` for one word.
            let callPattern = try Regex(#"\b"# + control + #"(?=\s*[({])"#).wordBoundaryKind(.simple)
            for call in layout.matches(of: callPattern) {
                let made = layout[call.range.upperBound...].prefixMatch(of: /\(\s*(\\\.\w+|token:\s*\.\w+)/)
                shown["control \(control)" + (made.map { "(\($0.output.1))" } ?? ""), default: []].insert(fileName)
            }
        }
        if layout.contains("LaunchAtLogin.Toggle") {
            shown["control LaunchAtLogin.Toggle", default: []].insert(fileName)
        }
    }
    return shown
}

/// The classic style rebuilds the old window's six panes around the same
/// settings the sidebar style's ten pages show: a setting added to a sidebar
/// page and forgotten in the classic panes — or the other way round — turns
/// this red, naming it and where it is shown.
@Test
func bothStylesShowTheSameSettings() throws {
    let sidebar = try settingsShown(inFilesUnder: "LyricsX/Settings/Pages")
    let classic = try settingsShown(inFilesUnder: "LyricsX/Settings/ClassicPanes")

    // The scan has to find the settings at all.
    #expect(sidebar.count >= 60, "the scan found only \(sidebar.keys.sorted()) on the sidebar pages")
    for known in ["setting general.strictSearchEnabled", "setting menuBar.touchBarLyricsEnabled", "control TargetLanguageField", "control LyricsSourceTokenTextField(token: .musixmatch)"] {
        #expect(sidebar[known] != nil, "the scan missed \(known) on the sidebar pages")
    }

    let onlySidebar = sidebar.filter { classic[$0.key] == nil }.map { "\($0.key) (\($0.value.sorted().joined(separator: ", ")))" }.sorted()
    let onlyClassic = classic.filter { sidebar[$0.key] == nil }.map { "\($0.key) (\($0.value.sorted().joined(separator: ", ")))" }.sorted()
    #expect(onlySidebar.isEmpty, "shown in the sidebar style only: \(onlySidebar)")
    #expect(onlyClassic.isEmpty, "shown in the classic style only: \(onlyClassic)")
}
