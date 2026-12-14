import AppKit
import Foundation
import Testing
@testable import LyricsXSettings

// `LegacySettingsKey.all` is the only place that says which `UserDefaults`
// key a field came from. A key missing from it is a preference the update
// silently resets; a key pointing at the wrong field moves a user's value
// somewhere else.

/// Every field of the snapshot, as `branch.field`, with its value described.
private func fieldValues(of snapshot: SettingsSnapshot) -> [String: String] {
    var values: [String: String] = [:]
    for branch in Mirror(reflecting: snapshot).children {
        guard let branchName = branch.label else { continue }
        for field in Mirror(reflecting: branch.value).children {
            guard let fieldName = field.label else { continue }
            values["\(branchName).\(fieldName)"] = String(describing: field.value)
        }
    }
    return values
}

/// A stored value the entry accepts and that differs from the field's
/// default, picked from what the field holds by default.
private func differentStoredValue(for key: LegacySettingsKey) throws -> [Any] {
    let pinkArchive = try legacyArchive(of: .systemPink)
    switch key.legacyValue(SettingsSnapshot()) {
    case let number as NSNumber where CFGetTypeID(number) == CFBooleanGetTypeID():
        return [NSNumber(value: !number.boolValue)]
    case let number as NSNumber:
        return [NSNumber(value: number.doubleValue + 7)]
    case is String:
        return ["a value from the test"]
    case is [String]:
        return [["a value from the test"]]
    case is Data:
        return [pinkArchive]
    default:
        // An empty optional: a string, a bookmark or a colour.
        return ["a value from the test", pinkArchive]
    }
}

/// The fields a key's migration writes, found by migrating a value into a
/// default snapshot and seeing what changed.
private func fieldsWritten(by key: LegacySettingsKey) throws -> [String] {
    let defaultFields = fieldValues(of: SettingsSnapshot())
    for storedValue in try differentStoredValue(for: key) {
        var snapshot = SettingsSnapshot()
        guard key.migrate(storedValue, &snapshot) else { continue }
        // What the field holds now reads back as what was stored.
        #expect((key.legacyValue(snapshot) as AnyObject).isEqual(storedValue), "\(key.name)")
        return fieldValues(of: snapshot).filter { defaultFields[$0.key] != $0.value }.map(\.key)
    }
    Issue.record("\(key.name) accepted none of the values tried")
    return []
}

@Test
func theLegacyKeyTableCoversEveryFieldOnce() throws {
    let allFields = Set(fieldValues(of: SettingsSnapshot()).keys)
    #expect(allFields.count == 66)
    #expect(LegacySettingsKey.all.count == 66)
    #expect(Set(LegacySettingsKey.all.map(\.name)).count == 66)

    var fieldsWithAKey: [String] = []
    for key in LegacySettingsKey.all {
        let fields = try fieldsWritten(by: key)
        #expect(fields.count == 1, "\(key.name) wrote \(fields)")
        fieldsWithAKey += fields
    }
    #expect(fieldsWithAKey.count == 66)
    #expect(Set(fieldsWithAKey) == allFields)
}

/// The names `LyricsX/Utility/Global.swift` declared: each field's name with
/// its first letter capitalised, except the translation fields that kept
/// their `AILyricsTranslation…` keys when AI translation stopped being the
/// only engine.
@Test
func eachLegacyKeyIsTheOneGlobalSwiftDeclared() throws {
    let exceptions = [
        "lyricsTranslationTargetLanguage": "AILyricsTranslationTargetLanguage",
        "aiLyricsTranslationEndpoint": "AILyricsTranslationEndpoint",
        "aiLyricsTranslationModel": "AILyricsTranslationModel",
        "aiLyricsTranslationPrompt": "AILyricsTranslationPrompt",
    ]
    for key in LegacySettingsKey.all {
        let fieldPath = try #require(try fieldsWritten(by: key).first)
        let fieldName = String(fieldPath.split(separator: ".").last ?? "")
        let expectedName = exceptions[fieldName] ?? fieldName.prefix(1).uppercased() + fieldName.dropFirst()
        #expect(key.name == expectedName, "\(fieldPath)")
    }
}

@Test
func anEmptyOptionalHasNoLegacyValue() throws {
    let snapshot = SettingsSnapshot()
    let emptyOptionalKeys = LegacySettingsKey.all.filter { $0.legacyValue(snapshot) == nil }.map(\.name)
    #expect(Set(emptyOptionalKeys) == [
        "LyricsCustomSavingPathBookmark",
        "MenuBarKaraokeProgressColor",
        "AppleMusicStorefront",
        "AppleMusicLanguage",
        "LyricsTranslationEngine",
        "PreferredLyricsTranslationLanguage",
    ])
}
