import Foundation
import Testing

// A page keeps its model in `@State`, whose initial value SwiftUI evaluates
// every time it makes the page's view value — on every update of the view
// around it — and throws away every time but the first. So a model's
// initializer only sets plain values; reading the Keychain or the settings,
// subscribing, and making the System Translation downloader happen in
// `start()` or `load()`, which the page calls when it appears. The models are
// in the app target, so this reads their sources, comments left out.

/// The models a page or sheet keeps in `@State`, and the file declaring each.
private let pageModels: [(file: String, type: String)] = [
    ("LyricsX/Settings/Pages/AppleMusicSettingsPage.swift", "AppleMusicSettingsPageModel"),
    ("LyricsX/Settings/Pages/AppleMusicSettingsPage.swift", "AppleMusicOverrideField"),
    ("LyricsX/Settings/Pages/GeneralSettingsPage.swift", "GlobalLyricsOffsetField"),
    ("LyricsX/Settings/Pages/LabSettingsPage.swift", "SearchLyricsPanelLayoutChoice"),
    ("LyricsX/Settings/Pages/LyricsSourcesSettingsPage.swift", "LyricsSourceTokenField"),
    ("LyricsX/Settings/Pages/TranslationSettingsPage.swift", "TranslationSettingsPageModel"),
    ("LyricsX/Settings/Sheets/NowPlayingApplicationsSheet.swift", "NowPlayingApplicationsSheetModel"),
    ("LyricsX/Settings/Sheets/PlaybackRouteLyricsOffsetsSheet.swift", "PlaybackRouteLyricsOffsetsSheetModel"),
]

/// What an initializer may not do: read the settings, `UserDefaults` or the
/// Keychain, subscribe, reach the app's services or make the downloader.
private let workInInitializers: [(pattern: String, description: String)] = [
    (#"@Dependency"#, "reads a dependency"),
    (#"\bdefaults(?!\w)"#, "reads UserDefaults"),
    (#"TokenStore(?!\w)"#, "reads the Keychain"),
    (#"\.sink(?!\w)|\.assign\(|publisher\("#, "subscribes"),
    (#"AppController\.shared|PlaybackRouteLyricsOffsetController"#, "reaches an app service"),
    (#"Downloader\(\)"#, "makes the downloader"),
    (#"reloadContent\(\)|load\(\)|start\(\)"#, "loads its content"),
]

@Test
func settingsPageModelsDoNoWorkWhenTheyAreMade() throws {
    var problems: [String] = []
    for pageModel in pageModels {
        let source = ApplicationSource.removingComments(from: try ApplicationSource.text(of: pageModel.file))
        guard let initializer = try ApplicationSource.initializerBody(ofClass: pageModel.type, in: source) else {
            continue
        }
        for work in workInInitializers where initializer.firstMatch(of: try Regex(work.pattern)) != nil {
            problems.append("\(pageModel.type).init \(work.description)")
        }
    }
    #expect(problems.isEmpty, "\(problems)")
}
