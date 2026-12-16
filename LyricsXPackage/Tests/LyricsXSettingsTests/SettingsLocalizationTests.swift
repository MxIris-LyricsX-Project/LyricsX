import Foundation
import Testing

// The SwiftUI settings pages look their text up in the app's
// `Localizable.xcstrings`, keyed by the English source text. The old AppKit
// window kept its translations in a catalog of its own, keyed by storyboard
// object ID, in 18 locales; proposal 0006 carried them over to the English
// keys once, with a script run by hand, and then deleted the old window and
// its catalog. These tests read the pages' Swift sources and the catalog as
// text: nothing is built or launched.

private let catalogURL = ApplicationSource.repositoryURL.appending(path: "LyricsX/Supporting Files/Localizable.xcstrings")

/// The keys the old window's text was renamed to when its translations were
/// carried over: each kept the old text's translations.
private let renamedKeys = [
    "Show / Hide settings window:",
    "Settings",
    "Highlight:",
]

/// Locales of a catalog that are not translations.
private let sourceLocales: Set<String> = ["en", "base"]

/// Locales steps 1–10 copied by hand, sometimes choosing between the old
/// catalog's competing translations; only their presence is checked.
private let handCopiedLocales: Set<String> = ["zh-Hans", "zh-Hant"]

// MARK: - String catalogs

private struct StringCatalog {
    struct Localization {
        let value: String
        let state: String?
    }

    struct Entry {
        let extractionState: String?
        let localizations: [String: Localization]
    }

    let entries: [String: Entry]

    init(contentsOf url: URL) throws {
        let data = try Data(contentsOf: url)
        let root = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let strings = try #require(root["strings"] as? [String: [String: Any]])
        var entries: [String: Entry] = [:]
        for (key, entry) in strings {
            var localizations: [String: Localization] = [:]
            for (locale, localization) in entry["localizations"] as? [String: [String: Any]] ?? [:] {
                guard let stringUnit = localization["stringUnit"] as? [String: Any],
                      let value = stringUnit["value"] as? String
                else { continue }
                localizations[locale] = Localization(value: value, state: stringUnit["state"] as? String)
            }
            entries[key] = Entry(extractionState: entry["extractionState"] as? String, localizations: localizations)
        }
        self.entries = entries
    }
}

// MARK: - The settings pages' strings

/// Marks an interpolation inside a literal read from Swift source.
private let interpolationMark: Character = "\u{0}"

/// A call whose first argument, a string literal, is looked up in the string
/// catalog: SwiftUI's `LocalizedStringKey` initializers and modifiers, the AI
/// sheet's `helpText(_:)`, `String(localized:)` and `NSLocalizedString`. The
/// literal has to follow the parenthesis, so `Text(verbatim:)` is left out.
private var localizedCallPattern: Regex<Substring> {
    /\b(?:(?:Text|Toggle|Button|Section|LabeledContent|ColorPicker|TextField|SecureField|Picker|TableColumn|helpText|help|alert|accessibilityLabel|NSLocalizedString)\(\s*|String\(\s*localized:\s*)"/
}

/// The literal starting at `startIndex`, right after its opening quote, with
/// each interpolation replaced by `interpolationMark`.
private func stringLiteral(in source: String, from startIndex: String.Index) -> String? {
    var literal = ""
    var index = startIndex
    while index < source.endIndex {
        let character = source[index]
        switch character {
        case "\"":
            return literal
        case "\n":
            return nil
        case "\\":
            let escapedIndex = source.index(after: index)
            let escaped = source[escapedIndex]
            if escaped == "(" {
                var depth = 1
                index = source.index(after: escapedIndex)
                while depth > 0, index < source.endIndex {
                    if source[index] == "(" {
                        depth += 1
                    } else if source[index] == ")" {
                        depth -= 1
                    }
                    index = source.index(after: index)
                }
                literal.append(interpolationMark)
                continue
            }
            if escaped == "u" {
                let openingBraceIndex = source.index(after: escapedIndex)
                guard let closingBraceIndex = source[openingBraceIndex...].firstIndex(of: "}"),
                      let scalarValue = UInt32(source[source.index(after: openingBraceIndex) ..< closingBraceIndex], radix: 16),
                      let scalar = Unicode.Scalar(scalarValue)
                else { return nil }
                literal.unicodeScalars.append(scalar)
                index = source.index(after: closingBraceIndex)
                continue
            }
            switch escaped {
            case "n": literal.append("\n")
            case "t": literal.append("\t")
            case "r": literal.append("\r")
            case "0": literal.append("\0")
            default: literal.append(escaped)
            }
            index = source.index(after: escapedIndex)
        default:
            literal.append(character)
            index = source.index(after: index)
        }
    }
    return nil
}

/// The Swift files the settings pages' strings are read from: everything in
/// `LyricsX/Settings/`, both window styles' pages, sheets and shared controls.
private func settingsSourceFiles() throws -> [String] {
    try ApplicationSource.swiftFiles(under: "LyricsX/Settings")
}

/// Every localizable literal in `LyricsX/Settings/`, with the files using it.
/// A literal only a comment holds is not shown, so it is left out.
private func settingsStringLiterals() throws -> [String: Set<String>] {
    try stringLiterals(inFiles: try settingsSourceFiles())
}

/// Every localizable literal in the Swift files at `paths`, relative to
/// `LyricsX/`, with the names of the files using it.
private func stringLiterals(inFiles paths: [String]) throws -> [String: Set<String>] {
    var literals: [String: Set<String>] = [:]
    for path in paths {
        let fileName = URL(filePath: path).lastPathComponent
        let source = try ApplicationSource.text(of: path)
        for match in source.matches(of: localizedCallPattern) {
            let literal = try #require(stringLiteral(in: source, from: match.range.upperBound), "\(fileName): unreadable literal")
            literals[literal, default: []].insert(fileName)
        }
    }
    return literals
}

/// A `String(localized:defaultValue:)` call: a key that is not the English
/// text, followed by the English text as its default value.
private var explicitKeyCallPattern: Regex<(Substring, key: Substring)> {
    /String\(\s*localized:\s*"(?<key>[^"\\\n]*)"\s*,\s*defaultValue:\s*"/
}

/// Each explicit key in the Swift files at `paths` — one that is not its own
/// English text, as the classic Source pane's — with the English default
/// values given to it.
private func explicitKeyDefaultValues(inFiles paths: [String]) throws -> [String: Set<String>] {
    var defaultValues: [String: Set<String>] = [:]
    for path in paths {
        let fileName = URL(filePath: path).lastPathComponent
        let source = try ApplicationSource.text(of: path)
        for match in source.matches(of: explicitKeyCallPattern) {
            let defaultValue = try #require(stringLiteral(in: source, from: match.range.upperBound), "\(fileName): unreadable default value")
            defaultValues[String(match.output.key), default: []].insert(defaultValue)
        }
    }
    return defaultValues
}

/// The catalog keys `literal` resolves to: itself, or with each
/// interpolation as a format specifier (`%@`, `%lld`, ...).
private func catalogKeys(for literal: String, in catalog: StringCatalog) throws -> [String] {
    guard literal.contains(interpolationMark) else {
        return catalog.entries[literal] == nil ? [] : [literal]
    }
    let pattern = literal
        .split(separator: interpolationMark, omittingEmptySubsequences: false)
        .map { NSRegularExpression.escapedPattern(for: String($0)) }
        .joined(separator: #"%(?:\d+\$)?(?:@|lld|ld|d|lf|f|llu|lu)"#)
    let expression = try NSRegularExpression(pattern: "^" + pattern + "$")
    return catalog.entries.keys.filter { key in
        expression.firstMatch(in: key, range: NSRange(key.startIndex..., in: key)) != nil
    }
}

/// The keys of `catalog` the settings pages use.
private func settingsCatalogKeys(in catalog: StringCatalog) throws -> Set<String> {
    var keys: Set<String> = []
    for literal in try settingsStringLiterals().keys {
        keys.formUnion(try catalogKeys(for: literal, in: catalog))
    }
    return keys
}

/// What keeps the strings in `literals` from showing translated: literals
/// with no catalog key, keys without simplified and traditional Chinese, keys
/// marked stale, and explicit keys whose English value in the catalog is not
/// the default value the code gives them (English would show the key, or a
/// text other than the code's).
private struct LocalizationProblems {
    var literalsWithoutKey: [String] = []
    var keysWithoutChinese: [String] = []
    var staleKeys: [String] = []
    var explicitKeysWithoutTheirEnglishValue: [String] = []
}

private func localizationProblems(
    of literals: [String: Set<String>],
    explicitKeyDefaultValues: [String: Set<String>],
    in catalog: StringCatalog
) throws -> LocalizationProblems {
    var problems = LocalizationProblems()
    for (key, defaultValues) in explicitKeyDefaultValues.sorted(by: { $0.key < $1.key }) {
        let englishValue = catalog.entries[key]?.localizations["en"]?.value
        if defaultValues.count != 1 || englishValue != defaultValues.first {
            problems.explicitKeysWithoutTheirEnglishValue.append("\(key): catalog \(englishValue ?? "none"), code \(defaultValues.sorted())")
        }
    }
    for (literal, files) in literals.sorted(by: { $0.key < $1.key }) {
        let keys = try catalogKeys(for: literal, in: catalog)
        let printableLiteral = literal.replacingOccurrences(of: String(interpolationMark), with: #"\(…)"#)
        if keys.isEmpty {
            problems.literalsWithoutKey.append("\(printableLiteral) (\(files.sorted().joined(separator: ", ")))")
        }
        for key in keys {
            let entry = try #require(catalog.entries[key])
            if !handCopiedLocales.isSubset(of: entry.localizations.keys) {
                problems.keysWithoutChinese.append(key)
            }
            if entry.extractionState == "stale" {
                problems.staleKeys.append(key)
            }
        }
    }
    return problems
}

// MARK: - Tests

/// Every string the settings pages show is a key of `Localizable.xcstrings`,
/// spelled as its English text, with the simplified and traditional Chinese
/// the project adds to every new string. A string that needs a key of its own
/// (`String(localized:defaultValue:)`) has its default value as its English
/// text in the catalog.
@Test
func everySettingsStringHasAnEnglishSourceKey() throws {
    let catalog = try StringCatalog(contentsOf: catalogURL)
    let literals = try settingsStringLiterals()
    #expect(literals.count > 150, "the scan found only \(literals.count) strings in LyricsX/Settings")

    let problems = try localizationProblems(
        of: literals,
        explicitKeyDefaultValues: try explicitKeyDefaultValues(inFiles: try settingsSourceFiles()),
        in: catalog
    )
    #expect(problems.literalsWithoutKey.isEmpty, "settings strings with no key in Localizable.xcstrings: \(problems.literalsWithoutKey)")
    #expect(problems.keysWithoutChinese.isEmpty, "settings strings without zh-Hans and zh-Hant: \(problems.keysWithoutChinese)")
    #expect(problems.staleKeys.isEmpty, "settings strings marked stale: \(problems.staleKeys)")
    #expect(problems.explicitKeysWithoutTheirEnglishValue.isEmpty, "settings strings whose English text is not their default value: \(problems.explicitKeysWithoutTheirEnglishValue)")
}

// MARK: - The classic window

/// The classic window's panes, and the shared controls both styles lay out.
private let classicPanesDirectory = "LyricsX/Settings/ClassicPanes"
private let sharedControlsDirectory = "LyricsX/Settings/Controls"

/// The Swift files the classic window's strings come from.
private func classicSourceFiles() throws -> [String] {
    try ApplicationSource.swiftFiles(in: classicPanesDirectory) + ApplicationSource.swiftFiles(in: sharedControlsDirectory)
}

/// Every string the classic settings window shows — its panes and the shared
/// controls in them — is a key spelled as its English text, or an explicit
/// key whose English text is its default value, with simplified and
/// traditional Chinese: the scan `everySettingsStringHasAnEnglishSourceKey`
/// runs reaches every one of those files, and each pane has strings it finds.
@Test
func everyClassicPaneStringHasAnEnglishSourceKey() throws {
    let catalog = try StringCatalog(contentsOf: catalogURL)
    let scannedFiles = Set(try settingsSourceFiles())
    let paneFiles = try ApplicationSource.swiftFiles(in: classicPanesDirectory)
    #expect(paneFiles.count == 6, "the classic window has \(paneFiles.count) panes in \(classicPanesDirectory)")

    let classicFiles = try classicSourceFiles()
    let unscannedFiles = classicFiles.filter { !scannedFiles.contains($0) }
    #expect(unscannedFiles.isEmpty, "classic window files the settings string scan does not read: \(unscannedFiles)")

    let literals = try stringLiterals(inFiles: classicFiles)
    let filesWithStrings = Set(literals.values.joined())
    let panesWithoutStrings = paneFiles
        .map { URL(filePath: $0).lastPathComponent }
        .filter { !filesWithStrings.contains($0) }
    #expect(panesWithoutStrings.isEmpty, "classic panes in which the scan finds no strings: \(panesWithoutStrings)")

    let problems = try localizationProblems(
        of: literals,
        explicitKeyDefaultValues: try explicitKeyDefaultValues(inFiles: classicFiles),
        in: catalog
    )
    #expect(problems.literalsWithoutKey.isEmpty, "classic window strings with no key in Localizable.xcstrings: \(problems.literalsWithoutKey)")
    #expect(problems.keysWithoutChinese.isEmpty, "classic window strings without zh-Hans and zh-Hant: \(problems.keysWithoutChinese)")
    #expect(problems.staleKeys.isEmpty, "classic window strings marked stale: \(problems.staleKeys)")
    #expect(problems.explicitKeysWithoutTheirEnglishValue.isEmpty, "classic window strings whose English text is not their default value: \(problems.explicitKeysWithoutTheirEnglishValue)")
}

/// The strings only the classic window shows that the old window (`0de42b3b`)
/// had translated, each with every locale the old window had it in. Frozen
/// from the old window's catalog, never recorded from the current one: it
/// says what the classic window should have, so it cannot drift along with a
/// catalog that loses a translation.
private let classicOnlyTranslationLocalesFixtureURL = ApplicationSource.repositoryURL
    .appending(path: "LyricsXPackage/Tests/LyricsXSettingsTests/Fixtures/ClassicOnlyTranslationLocales.json")

/// The text that only the classic layout shows — its pane and tab names, the
/// Source table's column headers — speaks every language the old window
/// spoke: each string the fixture lists is still on the classic window and
/// has a translation in each of its locales. Values are not compared.
@Test
func classicOnlyStringsCarryTheOldTranslations() throws {
    let catalog = try StringCatalog(contentsOf: catalogURL)
    let expectedLocales = try JSONDecoder().decode(
        [String: [String]].self,
        from: try Data(contentsOf: classicOnlyTranslationLocalesFixtureURL)
    )
    #expect(expectedLocales.count >= 5, "the fixture lists only \(expectedLocales.count) strings")

    let classicLiterals = try stringLiterals(inFiles: try classicSourceFiles())
    var stringsNotShown: [String] = []
    var missingTranslations: [String] = []
    for (key, locales) in expectedLocales.sorted(by: { $0.key < $1.key }) {
        if classicLiterals[key] == nil {
            stringsNotShown.append(key)
        }
        let localizations = catalog.entries[key]?.localizations ?? [:]
        let missingLocales = locales.filter { localizations[$0]?.value.isEmpty ?? true }
        if !missingLocales.isEmpty {
            missingTranslations.append("\(key): \(missingLocales.joined(separator: ", "))")
        }
    }
    #expect(stringsNotShown.isEmpty, "fixture strings the classic window no longer shows: \(stringsNotShown)")
    #expect(missingTranslations.isEmpty, "classic-only strings without the old window's translations: \(missingTranslations)")
}

/// The classic Source pane's title and its table's column header say what
/// the old window said — the lyrics sources, "歌词源" — through a key of their
/// own, while the "Source" key stays the search panel's column, "来源".
@Test
func theClassicSourcePaneKeepsTheOldWindowsWording() throws {
    let paneSource = try ApplicationSource.text(of: "\(classicPanesDirectory)/ClassicSourceSettingsPane.swift")
    let editorSource = try ApplicationSource.text(of: "\(sharedControlsDirectory)/LyricsSourceListEditor.swift")
    for source in [paneSource, editorSource] {
        #expect(source.contains(#"String(localized: "classicSettings.lyricsSource", defaultValue: "Source""#))
        #expect(!source.contains(#"Text("Source")"#))
        #expect(!source.contains(#"String(localized: "Source""#))
    }

    let catalog = try StringCatalog(contentsOf: catalogURL)
    let classicEntry = try #require(catalog.entries["classicSettings.lyricsSource"])
    #expect(classicEntry.localizations["en"]?.value == "Source")
    #expect(classicEntry.localizations["zh-Hans"]?.value == "歌词源")
    #expect(classicEntry.localizations["zh-Hant"]?.value == "歌詞來源")
    let searchPanelEntry = try #require(catalog.entries["Source"])
    #expect(searchPanelEntry.localizations["zh-Hans"]?.value == "来源")
}

/// Each settings string with translations beyond simplified and traditional
/// Chinese, and the locales it has a translation in, frozen from the catalog
/// once the old window's translations were carried over and the old catalog
/// deleted. Only which locales are there is frozen, never what they say.
private let translationLocalesFixtureURL = ApplicationSource.repositoryURL
    .appending(path: "LyricsXPackage/Tests/LyricsXSettingsTests/Fixtures/SettingsTranslationLocales.json")

/// Set to `1` to write `translationLocalesFixtureURL` from the catalog as it is
/// now; the test then fails once, so a recorded fixture is always looked at.
/// Record only to add or remove strings deliberately. Recording rewrites the
/// whole fixture from the catalog, so read the fixture's diff before
/// committing: a removed line, or a locale gone from one, is a lost
/// translation — put it back in the catalog and record again.
private let recordsTranslationLocalesFixture = ProcessInfo.processInfo.environment["LYRICSX_RECORD_SETTINGS_TRANSLATION_LOCALES"] == "1"

/// The settings strings in `catalog` with translations beyond Chinese, each
/// with every locale it has a translation in.
private func settingsTranslationLocales(in catalog: StringCatalog) throws -> [String: [String]] {
    let chineseAndSourceLocales = sourceLocales.union(handCopiedLocales)
    var translationLocales: [String: [String]] = [:]
    for key in try settingsCatalogKeys(in: catalog) {
        let locales = (catalog.entries[key]?.localizations ?? [:])
            .filter { locale, localization in !sourceLocales.contains(locale) && !localization.value.isEmpty }
            .keys
        if locales.contains(where: { !chineseAndSourceLocales.contains($0) }) {
            translationLocales[key] = locales.sorted()
        }
    }
    return translationLocales
}

/// The old window's translations stay with the settings pages' strings: every
/// string the fixture lists still has a translation in each of its locales,
/// the three renamed ones among them. Values are not compared, so a
/// translation can still be corrected; a locale that goes missing — an entry
/// edited by hand, an English key reworded — turns this red.
@Test
func carriedOverTranslationsStayInTheCatalog() throws {
    let catalog = try StringCatalog(contentsOf: catalogURL)
    if recordsTranslationLocalesFixture {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(try settingsTranslationLocales(in: catalog)).write(to: translationLocalesFixtureURL)
        Issue.record("Recorded \(translationLocalesFixtureURL.lastPathComponent); read its diff before committing — a removed line is a lost translation — then run again without LYRICSX_RECORD_SETTINGS_TRANSLATION_LOCALES.")
        return
    }

    let expectedLocales = try JSONDecoder().decode(
        [String: [String]].self,
        from: try Data(contentsOf: translationLocalesFixtureURL)
    )
    #expect(expectedLocales.count >= 81, "the fixture lists only \(expectedLocales.count) strings")
    for renamedKey in renamedKeys {
        #expect(expectedLocales[renamedKey] != nil, "the fixture does not list \(renamedKey)")
    }

    var missingTranslations: [String] = []
    for (key, locales) in expectedLocales.sorted(by: { $0.key < $1.key }) {
        let localizations = catalog.entries[key]?.localizations ?? [:]
        let missingLocales = locales.filter { localizations[$0]?.value.isEmpty ?? true }
        if !missingLocales.isEmpty {
            missingTranslations.append("\(key): \(missingLocales.joined(separator: ", "))")
        }
    }
    #expect(missingTranslations.isEmpty, "settings strings that lost translations: \(missingTranslations)")
}

/// The shortcut labels both window styles show name the settings window
/// "settings", as the menu item and the window title do; the other languages
/// keep the old label's translations (checked by
/// `carriedOverTranslationsStayInTheCatalog`).
@Test
func theSettingsWindowShortcutLabelSaysSettings() throws {
    let pageSource = try ApplicationSource.text(of: "LyricsX/Settings/Controls/ConflictCheckedShortcutRecorder.swift")
    #expect(pageSource.contains(#"(.togglePreferences, String(localized: "Show / Hide settings window:""#))
    #expect(!pageSource.localizedCaseInsensitiveContains("preferences window"))

    let catalog = try StringCatalog(contentsOf: catalogURL)
    #expect(catalog.entries["Show / Hide preferences window:"] == nil)
    let entry = try #require(catalog.entries["Show / Hide settings window:"])
    #expect(entry.localizations["zh-Hans"]?.value == "显示/隐藏设置窗口：")
    #expect(entry.localizations["zh-Hant"]?.value == "顯示/隱藏設定視窗：")
}
