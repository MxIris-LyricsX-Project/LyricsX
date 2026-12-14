import AppKit
import Combine
import Foundation
import LyricsXFoundation
import Testing
import UIFoundationSettings
@testable import LyricsXSettings

// The old AppKit settings window binds its controls to `values.<Key>`, where
// `<Key>` is the name the preference had in `UserDefaults`. Until 0006
// replaces that window, `SettingsBindingValues` stands where
// `NSUserDefaultsController.values` stood: the same names, the same value
// types, and a KVO notification whenever one of those values changes, so a
// control shows a change made anywhere else — another control, the status
// menu, a load.
//
// Nothing here opens a window or loads a storyboard: the proxy only speaks
// KVC and KVO, and the storyboards are read as text.

@MainActor
private func makeSettings() -> SettingsAccess {
    SettingsAccess(store: SettingsStore(defaultValue: Settings(), storage: InMemorySettingsStorage(), autoSaveDelay: .seconds(60)))
}

/// Two values as KVC hands them out, compared the way Cocoa Bindings would
/// see them.
private func legacyValuesAreEqual(_ first: Any?, _ second: Any?) -> Bool {
    switch (first, second) {
    case (nil, nil):
        true
    case let (first?, second?):
        (first as AnyObject).isEqual(second)
    default:
        false
    }
}

/// Records the keys KVO reports, in order, and what the settings looked like
/// when each report arrived.
private final class KeyValueObservationRecorder: NSObject {
    private(set) var notifiedKeys: [String] = []
    var onNotification: ((String) -> Void)?

    override func observeValue(
        forKeyPath keyPath: String?,
        of object: Any?,
        change: [NSKeyValueChangeKey: Any]?,
        context: UnsafeMutableRawPointer?
    ) {
        guard let keyPath else { return }
        notifiedKeys.append(keyPath)
        onNotification?(keyPath)
    }

    func removeNotifiedKeys() {
        notifiedKeys.removeAll()
    }
}

/// Observes every moved key on `values` for the duration of `body`.
@MainActor
private func observingEveryKey(
    of values: SettingsBindingValues,
    _ body: (KeyValueObservationRecorder) throws -> Void
) rethrows {
    let recorder = KeyValueObservationRecorder()
    let names = LegacySettingsKey.all.map(\.name)
    for name in names {
        values.addObserver(recorder, forKeyPath: name, options: [.new], context: nil)
    }
    defer {
        for name in names {
            values.removeObserver(recorder, forKeyPath: name)
        }
    }
    try body(recorder)
}

/// A plain object with a colour property, bound to the proxy the way the
/// desktop lyrics view binds its colours.
private final class ColorBindingTarget: NSObject {
    @objc dynamic var color: NSColor?
}

private func components(of color: NSColor?) -> [CGFloat] {
    guard let converted = color?.usingColorSpace(.sRGB) else { return [] }
    return [converted.redComponent, converted.greenComponent, converted.blueComponent, converted.alphaComponent]
}

// MARK: - Reading

@Test @MainActor
func bindingValuesReadTheModelUnderOldKeyNames() throws {
    let settings = makeSettings()
    settings.general.chineseConversionIndex = 2
    settings.desktopLyrics.desktopLyricsEnabled = false
    settings.desktopLyrics.desktopLyricsFontName = "Avenir"
    settings.lyricsSources.lyricsPriorityWindow = 12.5
    settings.filter.lyricsFilterKeys = ["one", "two"]
    settings.lyricsSources.appleMusicStorefront = "jp"
    settings.translation.lyricsTranslationTargetLanguage = "fr"
    let values = settings.bindingValues

    #expect(values.value(forKey: "ChineseConversionIndex") as? NSNumber == 2)
    #expect(values.value(forKey: "DesktopLyricsEnabled") as? NSNumber == false)
    #expect(values.value(forKey: "DesktopLyricsFontName") as? String == "Avenir")
    #expect(values.value(forKey: "LyricsPriorityWindow") as? NSNumber == 12.5)
    #expect(values.value(forKey: "LyricsFilterKeys") as? [String] == ["one", "two"])
    #expect(values.value(forKey: "AppleMusicStorefront") as? String == "jp")
    #expect(values.value(forKey: "AILyricsTranslationTargetLanguage") as? String == "fr")
    // An empty optional reads as nil, as a key UserDefaults never held did.
    #expect(values.value(forKey: "AppleMusicLanguage") == nil)
    // Through a key path, as `values.<Key>` in a storyboard reaches it.
    #expect(values.value(forKeyPath: "GlobalLyricsOffset") as? NSNumber == 0)

    // Every moved key reads as the field's value in UserDefaults' form.
    let snapshot = settings.snapshot.current
    for key in LegacySettingsKey.all {
        #expect(legacyValuesAreEqual(values.value(forKey: key.name), key.legacyValue(snapshot)), "\(key.name)")
    }
}

@Test @MainActor
func theBindingControllerVendsTheLiveBindingValues() {
    let controller = SettingsBindingController()
    #expect(controller.values === SettingsAccess.shared.bindingValues)
    // A storyboard finds the class by this name alone.
    #expect(NSClassFromString("SettingsBindingController") == SettingsBindingController.self)
}

// MARK: - Writing

@Test @MainActor
func aBindingWriteUpdatesTheModel() {
    let settings = makeSettings()
    let values = settings.bindingValues

    // A checkbox's value binding.
    values.setValue(NSNumber(value: true), forKey: "MenuBarLyricsEnabled")
    #expect(settings.menuBar.menuBarLyricsEnabled == true)
    #expect(settings.snapshot.current.menuBar.menuBarLyricsEnabled == true)

    // A pop-up's selectedIndex binding.
    values.setValue(NSNumber(value: 2), forKey: "ChineseConversionIndex")
    #expect(settings.general.chineseConversionIndex == 2)

    // A text field bound through a number formatter, or not.
    values.setValue(NSNumber(value: -250), forKey: "GlobalLyricsOffset")
    #expect(settings.general.globalLyricsOffset == -250)
    values.setValue("120", forKey: "GlobalLyricsOffset")
    #expect(settings.general.globalLyricsOffset == 120)

    values.setValue(NSNumber(value: 8.5), forKey: "LyricsPriorityWindow")
    #expect(settings.lyricsSources.lyricsPriorityWindow == 8.5)
    values.setValue("Menlo", forKey: "LyricsWindowFontName")
    #expect(settings.lyricsWindow.lyricsWindowFontName == "Menlo")
    values.setValue(["word"], forKey: "LyricsFilterKeys")
    #expect(settings.filter.lyricsFilterKeys == ["word"])

    // nil — Cocoa Bindings' null placeholder — empties an optional field.
    values.setValue("us", forKey: "AppleMusicStorefront")
    #expect(settings.lyricsSources.appleMusicStorefront == "us")
    values.setValue(nil, forKey: "AppleMusicStorefront")
    #expect(settings.lyricsSources.appleMusicStorefront == nil)
    values.setValue(NSNull(), forKey: "PreferredLyricsTranslationLanguage")
    #expect(settings.translation.preferredLyricsTranslationLanguage == nil)

    // ...and puts a field that cannot be empty back to its default, as
    // NSUserDefaultsController did by removing the key.
    values.setValue(nil, forKey: "MenuBarLyricsEnabled")
    #expect(settings.menuBar.menuBarLyricsEnabled == Settings.MenuBar.default.menuBarLyricsEnabled)
    values.setValue(nil, forKey: "LyricsWindowFontName")
    #expect(settings.lyricsWindow.lyricsWindowFontName == Settings.LyricsWindow.default.lyricsWindowFontName)

    // A value of the wrong type is ignored.
    values.setValue("not a number", forKey: "ChineseConversionIndex")
    #expect(settings.general.chineseConversionIndex == 2)
    values.setValue("Menlo", forKey: "LyricsWindowFontName")
    values.setValue(NSNumber(value: 3), forKey: "LyricsWindowFontName")
    #expect(settings.lyricsWindow.lyricsWindowFontName == "Menlo")
    values.setValue("word", forKey: "LyricsFilterKeys")
    #expect(settings.filter.lyricsFilterKeys == ["word"])
}

/// A preference bound in two places — `LoadLyricsBesideTrack` and
/// `UseSystemWideNowPlaying` are — has to show a change made through either.
@Test @MainActor
func aBindingWritePostsKVOForThatKey() {
    let settings = makeSettings()
    let values = settings.bindingValues
    let flippedValue = NSNumber(value: !settings.general.loadLyricsBesideTrack)

    observingEveryKey(of: values) { recorder in
        values.setValue(flippedValue, forKey: "LoadLyricsBesideTrack")
        #expect(recorder.notifiedKeys == ["LoadLyricsBesideTrack"])
        recorder.removeNotifiedKeys()

        // The same value again changes nothing in the model, but the controls
        // bound to the key are told to read it again, once, as
        // NSUserDefaultsController told them after every write.
        values.setValue(flippedValue, forKey: "LoadLyricsBesideTrack")
        #expect(recorder.notifiedKeys == ["LoadLyricsBesideTrack"])
        recorder.removeNotifiedKeys()

        // A refused value leaves the model alone and has the control read it again.
        let valueBeforeRefusal = settings.general.loadLyricsBesideTrack
        values.setValue("yes", forKey: "LoadLyricsBesideTrack")
        #expect(settings.general.loadLyricsBesideTrack == valueBeforeRefusal)
        #expect(recorder.notifiedKeys == ["LoadLyricsBesideTrack"])
        recorder.removeNotifiedKeys()

        // nil puts the default back and notifies once.
        values.setValue(nil, forKey: "LoadLyricsBesideTrack")
        #expect(settings.general.loadLyricsBesideTrack == Settings.General.default.loadLyricsBesideTrack)
        #expect(recorder.notifiedKeys == ["LoadLyricsBesideTrack"])
    }
}

// MARK: - KVO

@Test @MainActor
func aModelWritePostsKVOOnlyForChangedKeys() throws {
    let settings = makeSettings()
    let values = settings.bindingValues

    try observingEveryKey(of: values) { recorder in
        settings.desktopLyrics.desktopLyricsEnabled = false
        #expect(recorder.notifiedKeys == ["DesktopLyricsEnabled"])
        recorder.removeNotifiedKeys()

        // The same value again: the branch is written, nothing changes.
        settings.desktopLyrics.desktopLyricsEnabled = false
        #expect(recorder.notifiedKeys.isEmpty)

        // A whole branch replaced at once tells only the keys that differ.
        var menuBar = settings.menuBar
        menuBar.menuBarLyricsEnabled.toggle()
        menuBar.menuBarKaraokeProgressColor = ArchivedColor(.systemPink)
        settings.menuBar = menuBar
        #expect(Set(recorder.notifiedKeys) == ["MenuBarLyricsEnabled", "MenuBarKaraokeProgressColor"])
        #expect(recorder.notifiedKeys.count == 2)
        recorder.removeNotifiedKeys()

        // Replacing the model — what a load does — tells the keys whose
        // values the replacement holds differently.
        let replacement = Settings()
        replacement.desktopLyrics = settings.desktopLyrics
        replacement.menuBar = settings.menuBar
        replacement.general.globalLyricsOffset = 300
        settings.current = replacement
        #expect(recorder.notifiedKeys == ["GlobalLyricsOffset"])
        recorder.removeNotifiedKeys()

        // Settings decoded elsewhere never reach the live proxy.
        let decoded = try JSONDecoder().decode(Settings.self, from: JSONEncoder().encode(Settings()))
        decoded.general.globalLyricsOffset = 900
        #expect(recorder.notifiedKeys.isEmpty)
    }
}

/// The proposal's order: the snapshot reader, then its publishers, then the
/// bindings. A control's binding that reads the snapshot, or a subscriber
/// that the control's change sets off, sees the new value.
@Test @MainActor
func kvoArrivesAfterTheSnapshotAndItsPublishers() {
    let settings = makeSettings()
    let values = settings.bindingValues
    var events: [String] = []

    let cancellable = settings.snapshot.publisher(for: \.general.strictSearchEnabled)
        .dropFirst()
        .sink { _ in events.append("publisher") }
    observingEveryKey(of: values) { recorder in
        recorder.onNotification = { _ in
            events.append("kvo, snapshot \(settings.snapshot.current.general.strictSearchEnabled)")
        }
        settings.general.strictSearchEnabled = true
    }

    #expect(events == ["publisher", "kvo, snapshot true"])
    cancellable.cancel()
}

// MARK: - Colours

@Test @MainActor
func colourKeysVendArchivedData() throws {
    let settings = makeSettings()
    let values = settings.bindingValues
    let pinkArchive = try legacyArchive(of: .systemPink)
    settings.desktopLyrics.desktopLyricsColor = ArchivedColor(archivedData: pinkArchive)

    let vended = try #require(values.value(forKey: "DesktopLyricsColor") as? Data)
    #expect(vended == pinkArchive)

    // A colour well's binding hands back an archive; it is kept as it is.
    let greenArchive = try legacyArchive(of: .systemGreen)
    values.setValue(greenArchive, forKey: "LyricsWindowHighlightColor")
    #expect(settings.lyricsWindow.lyricsWindowHighlightColor.archivedData == greenArchive)

    // An archive that holds no colour is refused.
    let notAColour = try NSKeyedArchiver.archivedData(withRootObject: "text" as NSString, requiringSecureCoding: true)
    values.setValue(notAColour, forKey: "LyricsWindowHighlightColor")
    #expect(settings.lyricsWindow.lyricsWindowHighlightColor.archivedData == greenArchive)

    // The optional colour empties on nil and otherwise holds the archive.
    values.setValue(pinkArchive, forKey: "MenuBarKaraokeProgressColor")
    #expect(settings.menuBar.menuBarKaraokeProgressColor?.archivedData == pinkArchive)
    values.setValue(nil, forKey: "MenuBarKaraokeProgressColor")
    #expect(settings.menuBar.menuBarKaraokeProgressColor == nil)
    #expect(values.value(forKey: "MenuBarKaraokeProgressColor") == nil)
}

/// Both directions through the colour transformer the storyboards and the
/// desktop lyrics view name: a model change reaches a bound property as an
/// `NSColor`, and a colour the control hands back — reverse-transformed as
/// a control's binding does before `setValue(_:forKeyPath:)` — reaches the
/// model.
@Test @MainActor
func aColourBindingThroughTheTransformerWorksBothWays() throws {
    SecureColorUnarchiveTransformer.register()
    let settings = makeSettings()
    let values = settings.bindingValues
    settings.desktopLyrics.desktopLyricsShadowColor = ArchivedColor(.systemBlue)
    let target = ColorBindingTarget()
    target.bind(
        NSBindingName("color"),
        to: values,
        withKeyPath: "DesktopLyricsShadowColor",
        options: [.valueTransformerName: SecureColorUnarchiveTransformer.name]
    )
    defer { target.unbind(NSBindingName("color")) }

    #expect(components(of: target.color) == components(of: .systemBlue))

    settings.desktopLyrics.desktopLyricsShadowColor = ArchivedColor(.systemOrange)
    #expect(components(of: target.color) == components(of: .systemOrange))

    let bindingInformation = try #require(target.infoForBinding(NSBindingName("color")))
    let observedObject = try #require(bindingInformation[.observedObject] as? NSObject)
    let observedKeyPath = try #require(bindingInformation[.observedKeyPath] as? String)
    let transformer = try #require(ValueTransformer(forName: SecureColorUnarchiveTransformer.name))
    observedObject.setValue(transformer.reverseTransformedValue(NSColor.systemPurple), forKeyPath: observedKeyPath)

    #expect(components(of: settings.desktopLyrics.desktopLyricsShadowColor.color) == components(of: .systemPurple))
    #expect(components(of: target.color) == components(of: .systemPurple))
}

/// A plain boolean binding with Cocoa's `NSNegateBoolean` transformer, as the
/// desktop lyrics window's `hidden` binding has.
@Test @MainActor
func aBooleanBindingFollowsTheModel() {
    let settings = makeSettings()
    let values = settings.bindingValues
    let target = BooleanBindingTarget()
    target.bind(
        NSBindingName("isOn"),
        to: values,
        withKeyPath: "DesktopLyricsEnabled",
        options: [.valueTransformerName: NSValueTransformerName.negateBooleanTransformerName]
    )
    defer { target.unbind(NSBindingName("isOn")) }

    #expect(target.isOn == false)
    settings.desktopLyrics.desktopLyricsEnabled = false
    #expect(target.isOn == true)
}

private final class BooleanBindingTarget: NSObject {
    @objc dynamic var isOn = false
}

// MARK: - Coverage of the bound keys

/// `LyricsX/`, from this file's place in the repository.
private let applicationRepositoryURL = URL(filePath: #filePath)
    .deletingLastPathComponent() // SettingsBindingValuesTests.swift
    .deletingLastPathComponent() // LyricsXSettingsTests
    .deletingLastPathComponent() // Tests
    .deletingLastPathComponent() // LyricsXPackage

/// The two storyboards whose controls bind to `values.<Key>`.
private let storyboardURLs = ["Preferences.storyboard", "Main.storyboard"].map {
    applicationRepositoryURL.appending(path: "LyricsX/Supporting Files/Base.lproj/\($0)")
}

/// Every `X` in a `keyPath="values.X"` binding of the two storyboards.
private func storyboardBindingKeys() throws -> Set<String> {
    var keys: Set<String> = []
    for storyboardURL in storyboardURLs {
        let text = try String(contentsOf: storyboardURL, encoding: .utf8)
        let matches = text.matches(of: /keyPath="values\.([^"]+)"/)
        #expect(!matches.isEmpty, "\(storyboardURL.lastPathComponent) has no values.X binding")
        keys.formUnion(matches.map { String($0.output.1) })
    }
    return keys
}

/// The keys the app's code binds by name: through `bind(_:toSetting:)`, or
/// through the `bind(_:withDefaultName:)` family that bound to
/// `UserDefaults` before it.
private func codeBindingKeys() throws -> Set<String> {
    let sourceDirectoryURL = applicationRepositoryURL.appending(path: "LyricsX", directoryHint: .isDirectory)
    let enumerator = try #require(FileManager.default.enumerator(at: sourceDirectoryURL, includingPropertiesForKeys: nil))
    var keys: Set<String> = []
    for case let fileURL as URL in enumerator where fileURL.pathExtension == "swift" {
        let text = try String(contentsOf: fileURL, encoding: .utf8)
        for match in text.matches(of: /(?:withDefaultName|withUnmatchedDefaultName|toSetting): \.(\w+)/) {
            keys.insert(String(match.output.1))
        }
    }
    return keys
}

@Test @MainActor
func everyStoryboardBindingKeyHasAnEntry() throws {
    let values = makeSettings().bindingValues
    let storyboardKeys = try storyboardBindingKeys()
    #expect(storyboardKeys.count >= 40)

    let bindingKeyNames = Set(SettingsBindingKey.allCases.map(\.rawValue))
    for key in storyboardKeys.sorted() {
        #expect(LegacySettingsKey.named[key] != nil, "values.\(key) has no entry in the proxy")
        #expect(bindingKeyNames.contains(key), "values.\(key) has no SettingsBindingKey")
        if LegacySettingsKey.named[key] != nil {
            // Answers rather than raising NSUndefinedKeyException.
            _ = values.value(forKey: key)
        }
    }
}

@Test
func everyCodeBindingKeyHasAConstant() throws {
    let codeKeys = try codeBindingKeys()
    #expect(codeKeys.count >= 19)

    let constantNames = Set(SettingsBindingKey.allCases.map { String(describing: $0) })
    for key in codeKeys.sorted() {
        #expect(constantNames.contains(key), "the code binds .\(key), which has no SettingsBindingKey")
    }
}

/// Each constant names a bound key with an entry, under its field's name.
@Test
func everySettingsBindingKeyIsBoundAndHasAnEntry() throws {
    let boundKeys = try storyboardBindingKeys()
    let codeKeys = try codeBindingKeys()
    for key in SettingsBindingKey.allCases {
        let constantName = String(describing: key)
        #expect(LegacySettingsKey.named[key.rawValue] != nil, "\(constantName)")
        #expect(constantName.prefix(1).uppercased() + constantName.dropFirst() == key.rawValue, "\(constantName)")
        #expect(boundKeys.contains(key.rawValue) || codeKeys.contains(constantName), "\(constantName) is bound nowhere")
    }
}

// MARK: - What the bindings bind to

/// Every `values.X` binding in both storyboards goes to a
/// `SettingsBindingController`, and no `NSUserDefaultsController` is left to
/// bind to: a binding left on one would show, and write, the `UserDefaults`
/// value nothing reads any more.
@Test
func storyboardsHaveNoUserDefaultsController() throws {
    for storyboardURL in storyboardURLs {
        let storyboardName = storyboardURL.lastPathComponent
        let document = try XMLDocument(contentsOf: storyboardURL)
        let root = try #require(document.rootElement())

        #expect(try root.nodes(forXPath: "//userDefaultsController").isEmpty, "\(storyboardName) still has a userDefaultsController")

        let bindings = try root.nodes(forXPath: "//binding").compactMap { $0 as? XMLElement }.filter {
            $0.attribute(forName: "keyPath")?.stringValue?.hasPrefix("values.") == true
        }
        #expect(!bindings.isEmpty, "\(storyboardName) has no values.X binding")
        for binding in bindings {
            let keyPath = binding.attribute(forName: "keyPath")?.stringValue ?? ""
            let destinationIdentifier = try #require(binding.attribute(forName: "destination")?.stringValue, "\(storyboardName): \(keyPath)")
            let destinations = try root.nodes(forXPath: "//*[@id='\(destinationIdentifier)']").compactMap { $0 as? XMLElement }
            #expect(destinations.count == 1, "\(storyboardName): \(keyPath) binds to \(destinationIdentifier), found \(destinations.count) times")
            guard let destination = destinations.first else { continue }
            #expect(destination.name == "customObject", "\(storyboardName): \(keyPath) binds to a \(destination.name ?? "?")")
            #expect(
                destination.attribute(forName: "customClass")?.stringValue == "SettingsBindingController",
                "\(storyboardName): \(keyPath) binds to \(destination.attribute(forName: "customClass")?.stringValue ?? "no custom class")"
            )
            // The class is registered under its plain name; a module would
            // make the storyboard look for `<Module>.SettingsBindingController`.
            #expect(destination.attribute(forName: "customModule") == nil, "\(storyboardName): \(destinationIdentifier) names a module")
        }
    }
}

/// The app's code binds every moved preference through `bind(_:toSetting:)`,
/// which binds to the live ``SettingsBindingValues``, and none through the
/// `bind(_:withDefaultName:)` family, which bound to `UserDefaults.standard`.
@Test
func codeBindingsTargetSettingsBindingValues() throws {
    let movedKeyConstantNames = Set(LegacySettingsKey.all.map { $0.name.prefix(1).lowercased() + $0.name.dropFirst() })
    let sourceDirectoryURL = applicationRepositoryURL.appending(path: "LyricsX", directoryHint: .isDirectory)
    let enumerator = try #require(FileManager.default.enumerator(at: sourceDirectoryURL, includingPropertiesForKeys: nil))
    var settingBindingKeys: Set<String> = []
    var defaultsBindings: [String] = []
    for case let fileURL as URL in enumerator where fileURL.pathExtension == "swift" {
        let text = try String(contentsOf: fileURL, encoding: .utf8)
        for match in text.matches(of: /(?:withDefaultName|withUnmatchedDefaultName): \.(\w+)/)
            where movedKeyConstantNames.contains(String(match.output.1)) {
            defaultsBindings.append("\(fileURL.lastPathComponent): \(match.output.0)")
        }
        for match in text.matches(of: /toSetting: \.(\w+)/) {
            settingBindingKeys.insert(String(match.output.1))
        }
    }

    #expect(defaultsBindings.isEmpty, "still bound to UserDefaults: \(defaultsBindings)")
    // The desktop lyrics (10), the lyrics window (4), the Lab pane (4), the
    // Sources pane (1) and the Touch Bar (1).
    #expect(settingBindingKeys.count >= 19, "\(settingBindingKeys.sorted())")
}

/// `bind(_:toSetting:)` puts the colour transformer on exactly the keys whose
/// values are colour archives: without it a colour binds as `Data`, with it
/// any other value binds as nil.
@Test
func holdsArchivedColorMarksExactlyTheColourKeys() throws {
    let colourKeys: Set<SettingsBindingKey> = [
        .desktopLyricsColor, .desktopLyricsProgressColor, .desktopLyricsShadowColor, .desktopLyricsBackgroundColor,
        .lyricsWindowTextColor, .lyricsWindowHighlightColor,
    ]
    #expect(Set(SettingsBindingKey.allCases.filter(\.holdsArchivedColor)) == colourKeys)

    // Across the whole table: a key holds a colour archive when it takes an
    // archived colour and refuses other data, unlike the bookmark.
    let colourArchive = try legacyArchive(of: .systemPink)
    let otherData = Data([0x01, 0x02, 0x03])
    for key in LegacySettingsKey.all {
        var snapshot = SettingsSnapshot()
        let takesColourArchive = key.migrate(colourArchive, &snapshot)
        let takesOtherData = key.migrate(otherData, &snapshot)
        #expect(key.holdsArchivedColor == (takesColourArchive && !takesOtherData), "\(key.name)")
    }
}
