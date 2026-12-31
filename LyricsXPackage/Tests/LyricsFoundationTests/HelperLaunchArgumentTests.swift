import Foundation
import Testing

/// LyricsXHelper and the app share no module, so each spells the argument the
/// helper opens the app with. A mismatch still compiles, and the app then takes
/// the helper for the user and pushes in front of the player.
@Suite("Launch argument of LyricsXHelper")
struct HelperLaunchArgumentTests {
    private static let repositoryURL = URL(filePath: #filePath)
        .deletingLastPathComponent() // HelperLaunchArgumentTests.swift
        .deletingLastPathComponent() // LyricsFoundationTests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent() // LyricsXPackage

    /// The string literal a declaration in a source file is set to.
    private static func stringLiteral(of declaration: String, at relativePath: String) throws -> String {
        let source = try String(contentsOf: repositoryURL.appending(path: relativePath), encoding: .utf8)
        let line = try #require(source.split(separator: "\n").first { $0.contains("let \(declaration) = \"") })
        let parts = line.split(separator: "\"")
        try #require(parts.count > 1)
        return String(parts[1])
    }

    @Test("the app reads the argument the helper passes")
    func argumentMatches() throws {
        let argument = try Self.stringLiteral(of: "launchedByHelperArgument", at: "LyricsXHelper/AppDelegate.swift")
        let key = try Self.stringLiteral(of: "launchedByHelperKey", at: "LyricsX/Component/AppDelegate+WindowLifecycle.swift")
        #expect(argument == "-\(key)")
    }
}
