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
    static let shared = SettingsAccess(store: Settings.store, snapshot: .live)

    private let store: SettingsStore<Settings>

    private let changeRelay: SettingsChangeRelay

    /// The latest settings as plain values, readable from any queue.
    public nonisolated let snapshot: SettingsSnapshotReader

    init(store: SettingsStore<Settings>, snapshot: SettingsSnapshotReader = SettingsSnapshotReader()) {
        self.store = store
        self.snapshot = snapshot
        changeRelay = SettingsChangeRelay(snapshotReader: snapshot)
        attachChangeRelay(to: store.value, detachingFrom: nil)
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

    /// Reads `Settings.json` into the model. Call once at launch, before
    /// anything reads a setting.
    ///
    /// The store replaces its model with the decoded one, so the snapshot is
    /// moved over to it and refreshed in full.
    @discardableResult
    public func load() -> SettingsStore<Settings>.LoadOutcome {
        let previousValue = store.value
        // Resolves to the store's synchronous load(): this method is not async.
        let outcome = store.load()
        switch outcome {
        case .loaded:
            #log(.debug, "Loaded the stored settings.")
        case .noStoredData:
            #log(.debug, "No stored settings yet; the defaults stay.")
        case .failed(let error):
            #log(.error, "Could not read the stored settings; the defaults stay. (\(error, privacy: .public))")
        }
        attachChangeRelay(to: store.value, detachingFrom: previousValue)
        return outcome
    }

    /// Writes now instead of waiting out the store's auto-save delay, and
    /// cancels the pending write — without suspending.
    ///
    /// For `applicationShouldTerminate(_:)`, before replying `.terminateNow`:
    /// auto-save waits a second after the last edit, so a change made just
    /// before quitting is otherwise lost, and deferring the write behind
    /// `.terminateLater` deadlocks when `terminate(_:)` was itself called from
    /// a main-queue block.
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
