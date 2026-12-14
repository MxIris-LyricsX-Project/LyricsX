import Foundation
import Testing

// AppDelegate lives in the app target, which has no tests, so these read its
// source. Settings have to be loaded — migrated, the first time — after both
// UserDefaults migrations and the defaults registration they rely on, and
// before AppController, the first code to read a setting; and quitting has to
// write what the auto-save delay still holds.

/// `LyricsX/`, from this file's place in the repository.
private let applicationRepositoryURL = URL(filePath: #filePath)
    .deletingLastPathComponent() // ApplicationLifecycleOrderTests.swift
    .deletingLastPathComponent() // LyricsXSettingsTests
    .deletingLastPathComponent() // Tests
    .deletingLastPathComponent() // LyricsXPackage

private struct FunctionNotFound: Error {
    let name: String
}

/// The text between the braces of the first `func <name>` in `source`.
private func functionBody(named name: String, in source: String) throws -> Substring {
    guard let declaration = source.range(of: "func \(name)"),
          let openingBrace = source[declaration.upperBound...].firstIndex(of: "{") else {
        throw FunctionNotFound(name: name)
    }
    var depth = 0
    var index = openingBrace
    while index < source.endIndex {
        switch source[index] {
        case "{": depth += 1
        case "}":
            depth -= 1
            if depth == 0 { return source[source.index(after: openingBrace)..<index] }
        default: break
        }
        index = source.index(after: index)
    }
    throw FunctionNotFound(name: name)
}

private func appDelegateSource() throws -> String {
    try String(contentsOf: applicationRepositoryURL.appending(path: "LyricsX/Component/AppDelegate.swift"), encoding: .utf8)
}

@Test
func settingsLoadBeforeAppControllerStarts() throws {
    let body = try functionBody(named: "applicationDidFinishLaunching", in: try appDelegateSource())
    let sandboxMigration = try #require(body.range(of: "migrateFromSandboxIfNeeded()"))
    let sourceOrderingMigration = try #require(body.range(of: "migrateSourceOrderingModeIfNeeded()"))
    let defaultsRegistration = try #require(body.range(of: "registerUserDefaults()"))
    let settingsLoad = try #require(body.range(of: "loadSettings()"))
    let appController = try #require(body.range(of: "AppController.shared"))

    #expect(sandboxMigration.lowerBound < settingsLoad.lowerBound)
    #expect(sourceOrderingMigration.lowerBound < settingsLoad.lowerBound)
    #expect(defaultsRegistration.lowerBound < settingsLoad.lowerBound)
    #expect(settingsLoad.lowerBound < appController.lowerBound)
}

@Test
func quittingWritesPendingChanges() throws {
    let body = try functionBody(named: "applicationWillTerminate", in: try appDelegateSource())
    #expect(body.contains("flushSynchronously()"))
}
