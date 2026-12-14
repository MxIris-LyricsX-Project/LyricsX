import AppKit
import Foundation
import UIFoundationSettings
@testable import LyricsXSettings

/// What one migration test runs against: a `UserDefaults` domain of its own
/// standing in for the app's, and a directory of its own for `Settings.json`.
/// Tests run in parallel, so nothing here is shared between two of them, and
/// nothing touches `UserDefaults.standard` or its registration domain.
@MainActor
final class MigrationFixture {
    let directoryURL: URL
    let settingsFileURL: URL
    /// An absolute path, which CFPreferences takes as the domain's plist
    /// itself: the domain lives in the test's directory and goes with it,
    /// rather than leaving a file in ~/Library/Preferences.
    let domainName: String
    let legacyDefaults: UserDefaults

    /// - Parameter domain: what the old build stored in its defaults domain.
    init(domain: [String: Any] = [:]) throws {
        directoryURL = FileManager.default.temporaryDirectory
            .appending(path: "LyricsXSettingsTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        settingsFileURL = directoryURL.appending(path: "Settings.json")
        domainName = directoryURL.appending(path: "LegacyDefaults").path
        legacyDefaults = try unwrap(UserDefaults(suiteName: domainName))
        legacyDefaults.setPersistentDomain(domain, forName: domainName)
    }

    /// A file-backed settings access whose auto-save never fires within a
    /// test, so any write a test sees was an explicit one.
    func makeSettings() -> SettingsAccess {
        let store = SettingsStore(
            defaultValue: Settings(),
            storage: FileSystemSettingsStorage(fileURL: settingsFileURL),
            autoSaveDelay: .seconds(60)
        )
        return SettingsAccess(store: store, settingsFileURL: settingsFileURL)
    }

    func load(into settings: SettingsAccess) -> SettingsLoadResult {
        settings.load(legacyDefaults: legacyDefaults, legacyDomainName: domainName)
    }

    /// What `Settings.json` holds now, or `nil` when there is no file.
    func storedSettings() throws -> Settings? {
        guard FileManager.default.fileExists(atPath: settingsFileURL.path) else { return nil }
        return try JSONDecoder().decode(Settings.self, from: Data(contentsOf: settingsFileURL))
    }

    func currentDomain() -> NSDictionary? {
        legacyDefaults.persistentDomain(forName: domainName) as NSDictionary?
    }

    func cleanUp() {
        legacyDefaults.removePersistentDomain(forName: domainName)
        try? FileManager.default.removeItem(at: directoryURL)
    }
}

struct MissingValue: Error {}

func unwrap<Value>(_ value: Value?) throws -> Value {
    guard let value else { throw MissingValue() }
    return value
}

/// A colour archived the way GenericID's keyed-archive transformer did.
func legacyArchive(of color: NSColor) throws -> Data {
    try NSKeyedArchiver.archivedData(withRootObject: color, requiringSecureCoding: false)
}
