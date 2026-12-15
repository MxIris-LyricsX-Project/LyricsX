import Foundation
import Testing

// The SwiftUI settings pages look their text up in the app's
// `Localizable.xcstrings`, keyed by the English source text. The old AppKit
// window kept its translations in a catalog of its own, keyed by storyboard
// object ID, in 18 locales; proposal 0006 carried them over to the English
// keys once, with a script run by hand, and then deleted the old window and
// its catalog. These tests read the pages' Swift sources and the catalog as
// text: nothing is built or launched.

/// `LyricsX/`, from this file's place in the repository.
private let applicationRepositoryURL = URL(filePath: #filePath)
    .deletingLastPathComponent() // SettingsLocalizationTests.swift
    .deletingLastPathComponent() // LyricsXSettingsTests
    .deletingLastPathComponent() // Tests
    .deletingLastPathComponent() // LyricsXPackage

private let supportingFilesURL = applicationRepositoryURL.appending(path: "LyricsX/Supporting Files", directoryHint: .isDirectory)
private let catalogURL = supportingFilesURL.appending(path: "Localizable.xcstrings")
private let settingsSourceDirectoryURL = applicationRepositoryURL.appending(path: "LyricsX/Settings", directoryHint: .isDirectory)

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

/// Every localizable literal in `LyricsX/Settings/`, with the files using it.
private func settingsStringLiterals() throws -> [String: Set<String>] {
    let enumerator = try #require(FileManager.default.enumerator(at: settingsSourceDirectoryURL, includingPropertiesForKeys: nil))
    var literals: [String: Set<String>] = [:]
    for case let fileURL as URL in enumerator where fileURL.pathExtension == "swift" {
        let source = try String(contentsOf: fileURL, encoding: .utf8)
        for match in source.matches(of: localizedCallPattern) {
            let literal = try #require(stringLiteral(in: source, from: match.range.upperBound), "\(fileURL.lastPathComponent): unreadable literal")
            literals[literal, default: []].insert(fileURL.lastPathComponent)
        }
    }
    return literals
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

// MARK: - Tests

/// Every string the settings pages show is a key of `Localizable.xcstrings`,
/// spelled as its English text, with the simplified and traditional Chinese
/// the project adds to every new string.
@Test
func everySettingsStringHasAnEnglishSourceKey() throws {
    let catalog = try StringCatalog(contentsOf: catalogURL)
    let literals = try settingsStringLiterals()
    #expect(literals.count > 150, "the scan found only \(literals.count) strings in LyricsX/Settings")

    var literalsWithoutKey: [String] = []
    var keysWithoutChinese: [String] = []
    var staleKeys: [String] = []
    for (literal, files) in literals.sorted(by: { $0.key < $1.key }) {
        let keys = try catalogKeys(for: literal, in: catalog)
        let printableLiteral = literal.replacingOccurrences(of: String(interpolationMark), with: #"\(…)"#)
        if keys.isEmpty {
            literalsWithoutKey.append("\(printableLiteral) (\(files.sorted().joined(separator: ", ")))")
        }
        for key in keys {
            let entry = try #require(catalog.entries[key])
            if !handCopiedLocales.isSubset(of: entry.localizations.keys) {
                keysWithoutChinese.append(key)
            }
            if entry.extractionState == "stale" {
                staleKeys.append(key)
            }
        }
    }
    #expect(literalsWithoutKey.isEmpty, "settings strings with no key in Localizable.xcstrings: \(literalsWithoutKey)")
    #expect(keysWithoutChinese.isEmpty, "settings strings without zh-Hans and zh-Hant: \(keysWithoutChinese)")
    #expect(staleKeys.isEmpty, "settings strings marked stale: \(staleKeys)")
}

/// The old window's translations stay with the settings pages' strings: at
/// least the 81 strings that got them from it have translations beyond the
/// simplified and traditional Chinese every string gets, the three renamed
/// ones among them. The old catalog is gone, so this guards the count rather
/// than every translation, which the one-time migration checked.
@Test
func carriedOverTranslationsStayInTheCatalog() throws {
    let catalog = try StringCatalog(contentsOf: catalogURL)
    let settingsKeys = try settingsCatalogKeys(in: catalog)
    let otherLocales = sourceLocales.union(handCopiedLocales)

    func hasCarriedOverTranslations(_ key: String) -> Bool {
        let localizations = catalog.entries[key]?.localizations ?? [:]
        return localizations.contains { locale, localization in
            !otherLocales.contains(locale) && !localization.value.isEmpty
        }
    }

    let translatedKeys = settingsKeys.filter(hasCarriedOverTranslations)
    #expect(translatedKeys.count >= 81, "only \(translatedKeys.count) settings strings have translations beyond Chinese")
    for renamedKey in renamedKeys {
        #expect(hasCarriedOverTranslations(renamedKey), "\(renamedKey) lost the old window's translations")
    }
}

/// The Shortcuts page names the settings window "settings", as the menu item
/// and the window title do; the other languages keep the old label's
/// translations (checked by `carriedOverTranslationsStayInTheCatalog`).
@Test
func theSettingsWindowShortcutLabelSaysSettings() throws {
    let pageSource = try String(
        contentsOf: settingsSourceDirectoryURL.appending(path: "Pages/ShortcutSettingsPage.swift"),
        encoding: .utf8
    )
    #expect(pageSource.contains(#"(.togglePreferences, String(localized: "Show / Hide settings window:""#))
    #expect(!pageSource.localizedCaseInsensitiveContains("preferences window"))

    let catalog = try StringCatalog(contentsOf: catalogURL)
    #expect(catalog.entries["Show / Hide preferences window:"] == nil)
    let entry = try #require(catalog.entries["Show / Hide settings window:"])
    #expect(entry.localizations["zh-Hans"]?.value == "显示/隐藏设置窗口：")
    #expect(entry.localizations["zh-Hant"]?.value == "顯示/隱藏設定視窗：")
}
