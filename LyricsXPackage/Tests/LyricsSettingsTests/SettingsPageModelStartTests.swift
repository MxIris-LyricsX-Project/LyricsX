import Foundation
import Testing

// A page keeps its model in `@State`, whose initial value SwiftUI evaluates
// every time it makes the page's view value — on every update of the view
// around it — and throws away every time but the first. Making a model runs
// its initializers and the default values of its stored properties, so both
// only set plain values; reading the Keychain or the settings, subscribing,
// reaching the app's services and making the System Translation downloader
// happen in `start()` or `load()`, which the page calls when it appears. The
// models are in the app target, so this reads their sources.

/// The models found below must include these, so a change to how pages keep
/// their models cannot make the scan find none.
private let knownPageModels: Set<String> = [
    "AppleMusicSettingsPageModel",
    "AppleMusicOverrideField",
    "GlobalLyricsOffsetField",
    "SearchLyricsPanelLayoutChoice",
    "LyricsSourceTokenField",
    "TranslationSettingsPageModel",
    "NowPlayingApplicationsSheetModel",
    "PlaybackRouteLyricsOffsetsSheetModel",
]

/// What making a model may not do: read the settings, `UserDefaults` or the
/// Keychain, subscribe, reach the app's services or make the downloader.
private let workWhenMade: [(pattern: String, description: String)] = [
    (#"@Dependency"#, "reads a dependency"),
    (#"\bdefaults(?!\w)"#, "reads UserDefaults"),
    (#"TokenStore(?!\w)"#, "reads the Keychain"),
    (#"\.sink(?!\w)|\.assign\(|publisher\("#, "subscribes"),
    (#"LyricsPlaybackCoordinator\.shared|LyricsProviderCoordinator|PlaybackRouteLyricsOffsetController"#, "reaches an app service"),
    (#"Downloader\(\)"#, "makes the downloader"),
    (#"reloadContent\(\)|load\(\)|start\(\)"#, "loads its content"),
]

/// Every class declared in `LyricsX/Settings/` that a page, sheet or control
/// makes as the initial value of an `@State` property, in its declaration or
/// through `State(initialValue:)`, with the file declaring it.
private func pageModels() throws -> [(file: String, type: String)] {
    var sources: [String: String] = [:]
    for path in try ApplicationSource.swiftFiles(under: "LyricsX/Settings") {
        sources[path] = try ApplicationSource.text(of: path)
    }
    var madeInState: Set<String> = []
    for source in sources.values {
        // `@State private var model = Model()`, and a control's
        // `_field = State(initialValue: Field(token))` for a model it makes
        // from its own parameters.
        for match in source.matches(of: /@State\s+(?:private\s+)?var\s+\w+\s*=\s*(\w+)\s*[(<]/) {
            madeInState.insert(String(match.output.1))
        }
        for match in source.matches(of: /\bState\(initialValue:\s*(\w+)\s*[(<]/) {
            madeInState.insert(String(match.output.1))
        }
    }
    var models: [(file: String, type: String)] = []
    for (path, source) in sources.sorted(by: { $0.key < $1.key }) {
        for match in source.matches(of: /\bclass\s+(\w+)/) where madeInState.contains(String(match.output.1)) {
            models.append((path, String(match.output.1)))
        }
    }
    return models
}

@Test
func settingsPageModelsDoNoWorkWhenTheyAreMade() throws {
    let models = try pageModels()
    #expect(Set(models.map(\.type)).isSuperset(of: knownPageModels), "the scan found only \(models.map(\.type))")

    var problems: [String] = []
    for model in models {
        let source = try ApplicationSource.text(of: model.file)
        let initializers = try ApplicationSource.initializerBodies(ofType: model.type, in: source)
        let defaultValues = try ApplicationSource.storedPropertyDefaultValues(ofType: model.type, in: source)
        let runWhenMade = initializers.map { ("an initializer", $0) } + defaultValues.map { ("a default value", $0) }
        for (place, code) in runWhenMade {
            for work in workWhenMade where code.firstMatch(of: try Regex(work.pattern)) != nil {
                problems.append("\(model.type): \(place) \(work.description): \(code.trimmingCharacters(in: .whitespacesAndNewlines))")
            }
        }
    }
    #expect(problems.isEmpty, "\(problems)")
}
