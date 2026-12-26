import Foundation
import UIFoundationSettings

/// A `SettingsStorage` that keeps the payload in memory and never touches the
/// file system.
///
/// Backs the `\.settings` dependency's preview value, so a preview — or a
/// context that forgot to inject the dependency — cannot read or overwrite the
/// real `Settings.json`. Tests use it for the same reason.
///
/// Synchronous like `FileSystemSettingsStorage`, so the store's synchronous
/// `save()`, the one the app takes as it quits, behaves the same against it.
final class InMemorySettingsStorage: SettingsStorage, @unchecked Sendable {
    private let lock = NSLock()
    private var storedData: Data?

    init(storedData: Data? = nil) {
        self.storedData = storedData
    }

    func save(_ data: Data) throws {
        lock.withLock { storedData = data }
    }

    func load() throws -> Data {
        try lock.withLock {
            guard let storedData else {
                // The store reads this exact error as "nothing written yet"
                // and keeps its default value instead of reporting a failure.
                throw FileSystemSettingsStorage.LoadError.noStoredData
            }
            return storedData
        }
    }

    /// What the last save wrote, for tests that assert persistence happened.
    func decodedSettings() throws -> Settings? {
        guard let storedData = lock.withLock({ storedData }) else { return nil }
        return try JSONDecoder().decode(Settings.self, from: storedData)
    }
}
