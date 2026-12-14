import Foundation
import Testing
@testable import LyricsXSettings

// A moved preference has one declaration, its field in `Settings`, and one
// default, the field's. A `UserDefaults` key left declared in the app could be
// read or written again, which reads a value frozen at the update and writes
// one nothing reads; a default left registered for it is a second default
// that can drift from the model's.

/// `LyricsX/`, from this file's place in the repository.
private let applicationRepositoryURL = URL(filePath: #filePath)
    .deletingLastPathComponent() // RetiredDefaultsTests.swift
    .deletingLastPathComponent() // LyricsXSettingsTests
    .deletingLastPathComponent() // Tests
    .deletingLastPathComponent() // LyricsXPackage

private func applicationSource(_ relativePath: String) throws -> String {
    try String(contentsOf: applicationRepositoryURL.appending(path: relativePath), encoding: .utf8)
}

/// The two moved preferences the app still writes into `sharedDefaults`, the
/// suite LyricsXHelper reads them from under their old names. Declared for
/// that suite, not for `UserDefaults.standard`.
private let keysMirroredForTheHelper: Set<String> = ["LaunchAndQuitWithPlayer", "PreferredPlayerIndex"]

@Test
func movedKeysAreDeclaredOnlyInLyricsXSettings() throws {
    let globalSource = try applicationSource("LyricsX/Utility/Global.swift")
    let declarations = globalSource.matches(of: /static let (\w+) = Key<[^\n]*>\("(\w+)"/).map {
        (propertyName: String($0.output.1), keyName: String($0.output.2))
    }
    // The pattern still finds what stays, such as the data tables.
    #expect(declarations.contains { $0.keyName == "NoSearchingTrackIds" })

    let retiredPropertyNames = Set(movedKeyDeclarationsBeforeSettingsMigration.keys)
        .union(unusedKeyDeclarationsBeforeSettingsMigration.keys)
    let retiredKeyNames = Set(movedKeyDeclarationsBeforeSettingsMigration.values)
        .union(unusedKeyDeclarationsBeforeSettingsMigration.values)

    let propertiesStillDeclared = declarations.map(\.propertyName).filter(retiredPropertyNames.contains)
    #expect(propertiesStillDeclared.isEmpty)
    let keysStillDeclared = Set(declarations.map(\.keyName)).intersection(retiredKeyNames)
    #expect(keysStillDeclared.subtracting(keysMirroredForTheHelper).isEmpty)
}

@Test
func registeredDefaultsCoverOnlyKeptKeys() throws {
    let movedKeyNames = Set(movedKeyDeclarationsBeforeSettingsMigration.values)

    // The plist: no moved key, and neither of the two inset keys nothing read.
    let plistURL = applicationRepositoryURL.appending(path: "LyricsX/Supporting Files/UserDefaults.plist")
    let plist = try #require(
        PropertyListSerialization.propertyList(from: Data(contentsOf: plistURL), format: nil) as? [String: Any]
    )
    let registeredKeys = Set(plist.keys)
    #expect(registeredKeys.intersection(movedKeyNames).isEmpty)
    #expect(registeredKeys.isDisjoint(with: ["DesktopLyricsInsetBottom", "DesktopLyricsInsetBottomEnabled"]))

    // The registration in code: from `func registerUserDefaults()` to the
    // end of its body.
    let delegateSource = try applicationSource("LyricsX/Component/AppDelegate.swift")
    let functionStart = try #require(delegateSource.range(of: "func registerUserDefaults()"))
    let functionEnd = try #require(delegateSource.range(of: "\n    }\n", range: functionStart.upperBound..<delegateSource.endIndex))
    let functionBody = delegateSource[functionStart.upperBound..<functionEnd.lowerBound]
    let keysRegisteredInCode = Set(functionBody.matches(of: /\.(\w+):/).map { String($0.output.1) })
    // The pattern still finds what stays.
    #expect(keysRegisteredInCode.contains("desktopLyricsXPositionFactor"))
    #expect(keysRegisteredInCode.isDisjoint(with: movedKeyDeclarationsBeforeSettingsMigration.keys))
}
