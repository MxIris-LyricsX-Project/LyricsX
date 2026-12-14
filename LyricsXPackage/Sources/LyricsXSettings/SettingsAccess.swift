@_exported import Dependencies
import Foundation
import OSToolbox
import UIFoundationSettings

/// The app's way to the one settings store, reached through
/// `@Dependency(\.settings)`.
///
/// Reads and writes go through to the store's current ``Settings`` object, so
/// `settings.desktopLyrics.desktopLyricsEnabled = false` saves like any other
/// edit and keeps the model's branch-level observation. Background code reads
/// ``snapshot`` instead (or `@Dependency(\.settingsSnapshot)`, the same object
/// for the live instance).
@MainActor
@Loggable
@dynamicMemberLookup
public final class SettingsAccess {
    /// The app's instance: the store backed by `Settings.json`, and the
    /// process-wide snapshot reader.
    static let shared = SettingsAccess(store: Settings.store, snapshot: .live, settingsFileURL: Settings.settingsFileURL)

    private let store: SettingsStore<Settings>

    private let changeRelay: SettingsChangeRelay

    /// The file `store` keeps the settings in, which a load that cannot read
    /// it moves aside; `nil` for a store that keeps them elsewhere, such as in
    /// memory.
    private let settingsFileURL: URL?

    /// The latest settings as plain values, readable from any queue.
    public nonisolated let snapshot: SettingsSnapshotReader

    /// What the old AppKit settings window's Cocoa Bindings, and the code
    /// bindings beside it, bind to: the preferences under their old
    /// `UserDefaults` names. Goes when the settings window moves to SwiftUI.
    public let bindingValues: SettingsBindingValues

    init(store: SettingsStore<Settings>, snapshot: SettingsSnapshotReader = SettingsSnapshotReader(), settingsFileURL: URL? = nil) {
        self.store = store
        self.snapshot = snapshot
        self.settingsFileURL = settingsFileURL
        bindingValues = SettingsBindingValues(snapshotReader: snapshot)
        changeRelay = SettingsChangeRelay(snapshotReader: snapshot, bindingValues: bindingValues)
        attachChangeRelay(to: store.value, detachingFrom: nil)
        bindingValues.settingsAccess = self
    }

    /// The store's current model. Replacing it moves the snapshot over to the
    /// new model.
    public var current: Settings {
        get {
            assertOnMainQueue()
            return store.value
        }
        set {
            assertOnMainQueue()
            let previousValue = store.value
            store.value = newValue
            attachChangeRelay(to: newValue, detachingFrom: previousValue)
        }
    }

    public subscript<Value>(dynamicMember keyPath: ReferenceWritableKeyPath<Settings, Value>) -> Value {
        get { current[keyPath: keyPath] }
        set { current[keyPath: keyPath] = newValue }
    }

    /// Reads `Settings.json` into the model, or — the first launch after the
    /// update — migrates the preferences from `UserDefaults` and writes the
    /// file. Call once at launch, before anything reads a setting.
    ///
    /// - When the file reads, it is used as it is; `UserDefaults` is not
    ///   consulted.
    /// - When there is no file, the values the user set in `legacyDomainName`
    ///   are copied and the file is written at once: its existence is what
    ///   marks the migration done.
    /// - When the file cannot be read, it is renamed
    ///   `Settings.unreadable-<time>.json` beside itself, and the migration
    ///   runs as if there were none: the values in `UserDefaults` are the
    ///   user's from before the update, closer to their settings than the
    ///   defaults.
    ///
    /// `UserDefaults` is only read, never written.
    ///
    /// - Parameters:
    ///   - legacyDefaults: where the earlier build kept the preferences.
    ///   - legacyDomainName: its persistent domain — the bundle identifier for
    ///     the app. Only this domain is read, so a registered default is never
    ///     taken for a value the user set.
    @discardableResult
    public func load(legacyDefaults: UserDefaults = .standard, legacyDomainName: String) -> SettingsLoadResult {
        let previousValue = store.value
        // Resolves to the store's synchronous load(): this method is not async.
        let outcome = store.load()
        attachChangeRelay(to: store.value, detachingFrom: previousValue)

        switch outcome {
        case .loaded:
            #log(.debug, "Loaded the stored settings.")
            return .loaded
        case .noStoredData:
            let migration = migrate(from: legacyDefaults, domainName: legacyDomainName)
            return .migrated(copiedKeyCount: migration.copiedKeys.count, skippedKeys: migration.skippedKeys)
        case .failed(let error):
            #log(.error, "Could not read the stored settings; migrating from UserDefaults again. (\(error, privacy: .public))")
            let keptFileURL = keepUnreadableSettingsFile()
            // UIFoundation 0.53.1 keeps saving after a failed load. Its next
            // release suspends saving until `store.resumeSaving()`: when the
            // dependency moves past 0.53.1, call that here, now that the
            // unreadable file is out of the way, or nothing is ever written
            // again. `anUnreadableFileIsMovedAsideAndTheOldValuesMigrated`
            // turns red when that is missing.
            let migration = migrate(from: legacyDefaults, domainName: legacyDomainName)
            return .recoveredFromUnreadableFile(movedTo: keptFileURL, copiedKeyCount: migration.copiedKeys.count)
        }
    }

    /// Copies the user's values from `domainName` into the model and writes
    /// the file before returning.
    private func migrate(from legacyDefaults: UserDefaults, domainName: String) -> SettingsMigration.Outcome {
        let domain = legacyDefaults.persistentDomain(forName: domainName) ?? [:]
        var snapshot = SettingsSnapshot(store.value)
        let migration = SettingsMigration.migrate(domain: domain, into: &snapshot)
        apply(snapshot)
        #log(.info, "Migrated \(migration.copiedKeys.count, privacy: .public) settings from UserDefaults; skipped \(migration.skippedKeys, privacy: .public).")
        do {
            // Resolves to the store's synchronous save(): this method is not async.
            try store.save()
        } catch {
            // The values are in the model; auto-save tries again with the next
            // edit, and the next launch migrates again until the file exists.
            #log(.error, "Could not write the migrated settings. (\(error, privacy: .public))")
        }
        return migration
    }

    /// Writes each branch of `snapshot` that differs into the model, through
    /// its `didSet`, so the snapshot reader follows.
    func apply(_ snapshot: SettingsSnapshot) {
        let settings = store.value
        if settings.general != snapshot.general { settings.general = snapshot.general }
        if settings.desktopLyrics != snapshot.desktopLyrics { settings.desktopLyrics = snapshot.desktopLyrics }
        if settings.lyricsWindow != snapshot.lyricsWindow { settings.lyricsWindow = snapshot.lyricsWindow }
        if settings.menuBar != snapshot.menuBar { settings.menuBar = snapshot.menuBar }
        if settings.filter != snapshot.filter { settings.filter = snapshot.filter }
        if settings.lyricsSources != snapshot.lyricsSources { settings.lyricsSources = snapshot.lyricsSources }
        if settings.translation != snapshot.translation { settings.translation = snapshot.translation }
        if settings.lab != snapshot.lab { settings.lab = snapshot.lab }
    }

    /// Renames a settings file that did not decode to
    /// `Settings.unreadable-<time>.json` beside it, before anything is saved
    /// over it: a later build, or a person, may still read it. Never over an
    /// earlier one.
    ///
    /// - Returns: where it went, or `nil` when there is no file to move or the
    ///   move failed.
    private func keepUnreadableSettingsFile() -> URL? {
        guard let settingsFileURL else { return nil }
        let directoryURL = settingsFileURL.deletingLastPathComponent()
        let baseName = settingsFileURL.deletingPathExtension().lastPathComponent
        let timestamp = Self.unreadableFileTimestampFormatter.string(from: Date())
        var keptFileURL = directoryURL.appending(path: "\(baseName).unreadable-\(timestamp).json")
        var attempt = 2
        while FileManager.default.fileExists(atPath: keptFileURL.path) {
            keptFileURL = directoryURL.appending(path: "\(baseName).unreadable-\(timestamp)-\(attempt).json")
            attempt += 1
        }
        do {
            try FileManager.default.moveItem(at: settingsFileURL, to: keptFileURL)
            #log(.error, "Kept the unreadable settings as \(keptFileURL.path, privacy: .public).")
            return keptFileURL
        } catch {
            #log(.error, "Could not move the unreadable settings aside. (\(error, privacy: .public))")
            return nil
        }
    }

    private static let unreadableFileTimestampFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        return formatter
    }()

    /// Writes `renewedBookmark` — the custom lyrics folder's bookmark, renewed
    /// after the folder moved — over `staleBookmark`, the bookmark it was
    /// renewed from, unless the stored bookmark is no longer that one: the user
    /// chose another folder or cleared it, or another read renewed it first.
    /// Returns whether it wrote.
    @discardableResult
    public func replaceCustomSavingPathBookmark(_ staleBookmark: Data, with renewedBookmark: Data) -> Bool {
        guard current.general.lyricsCustomSavingPathBookmark == staleBookmark else {
            return false
        }
        current.general.lyricsCustomSavingPathBookmark = renewedBookmark
        return true
    }

    /// Writes now instead of waiting out the store's auto-save delay, and
    /// cancels the pending write — without suspending.
    ///
    /// For quitting — the app calls it at the end of
    /// `applicationWillTerminate(_:)`: auto-save waits a second after the
    /// last edit, so a change made just before quitting is otherwise lost.
    /// Call it synchronously; deferring the write behind `.terminateLater`
    /// deadlocks when `terminate(_:)` was itself called from a main-queue block.
    public func flushSynchronously() {
        do {
            // Resolves to the store's synchronous save(): this method is not async.
            try store.save()
        } catch {
            #log(.error, "Could not write the settings. (\(error, privacy: .public))")
        }
    }

    /// An instance that persists nowhere, with a snapshot reader of its own.
    /// Backs the dependency's preview value; tests use it too.
    static var preview: SettingsAccess {
        SettingsAccess(store: SettingsStore(defaultValue: Settings(), storage: InMemorySettingsStorage()))
    }

    /// Catches, in Debug builds, Swift 5 code that reaches this main-actor
    /// class from another queue: the compiler only warns there. Code off the
    /// main thread reads ``snapshot``.
    private func assertOnMainQueue() {
        #if DEBUG
        dispatchPrecondition(condition: .onQueue(.main))
        #endif
    }

    /// Makes `settings` the model whose changes reach the snapshot, and
    /// refreshes the whole snapshot from it.
    private func attachChangeRelay(to settings: Settings, detachingFrom previousSettings: Settings?) {
        if let previousSettings, previousSettings !== settings {
            previousSettings.changeRelay = nil
        }
        settings.changeRelay = changeRelay
        changeRelay.settingsDidChange(SettingsSnapshot(settings))
    }
}
