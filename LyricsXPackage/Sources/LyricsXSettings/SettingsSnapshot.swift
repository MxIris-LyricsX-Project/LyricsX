import Combine
import Foundation
import os

/// Every branch of ``Settings`` as plain values, for code that reads
/// preferences off the main thread.
public struct SettingsSnapshot: Sendable, Equatable {
    public var general: Settings.General
    public var desktopLyrics: Settings.DesktopLyrics
    public var lyricsWindow: Settings.LyricsWindow
    public var menuBar: Settings.MenuBar
    public var filter: Settings.Filter
    public var lyricsSources: Settings.LyricsSources
    public var translation: Settings.Translation
    public var lab: Settings.Lab

    /// Every branch at its default.
    public init() {
        general = .default
        desktopLyrics = .default
        lyricsWindow = .default
        menuBar = .default
        filter = .default
        lyricsSources = .default
        translation = .default
        lab = .default
    }

    init(_ settings: Settings) {
        general = settings.general
        desktopLyrics = settings.desktopLyrics
        lyricsWindow = settings.lyricsWindow
        menuBar = settings.menuBar
        filter = settings.filter
        lyricsSources = settings.lyricsSources
        translation = settings.translation
        lab = settings.lab
    }
}

/// The latest ``SettingsSnapshot``, readable from any queue, and publishers of
/// its values.
///
/// The live model refreshes it from each branch's `didSet`, so by the time a
/// write on the main thread returns, ``current`` already has the new value on
/// every queue — what `UserDefaults` promised before the move.
///
/// Combine's subjects are not marked `Sendable`, but they lock internally; the
/// one here is sent to only from the main thread, through the relay.
public final class SettingsSnapshotReader: Sendable {
    /// The reader of the app's live settings. Not main-actor isolated, so a
    /// background queue resolving `\.settingsSnapshot` first never has to
    /// reach the main actor to build it.
    public static let live = SettingsSnapshotReader()

    private let state: OSAllocatedUnfairLock<SettingsSnapshot>

    private nonisolated(unsafe) let subject: CurrentValueSubject<SettingsSnapshot, Never>

    /// A reader holding the defaults until a model is attached to it.
    public init(_ initialSnapshot: SettingsSnapshot = SettingsSnapshot()) {
        state = OSAllocatedUnfairLock(initialState: initialSnapshot)
        subject = CurrentValueSubject(initialSnapshot)
    }

    /// The settings as of the last write. Safe on any queue.
    public var current: SettingsSnapshot {
        state.withLock { $0 }
    }

    /// The value at `keyPath` now, then each time it changes, sent on the
    /// thread that wrote it (the main thread). A write that leaves the value
    /// as it was sends nothing.
    public func publisher<Value: Equatable>(for keyPath: KeyPath<SettingsSnapshot, Value>) -> AnyPublisher<Value, Never> {
        subject
            .map { $0[keyPath: keyPath] }
            .removeDuplicates()
            .eraseToAnyPublisher()
    }

    /// Stores `snapshot`, then tells the publishers: a subscriber reading
    /// ``current`` from its handler sees the value it was sent.
    func replace(with snapshot: SettingsSnapshot) {
        let previousSnapshot = state.withLock { storedSnapshot in
            let previousSnapshot = storedSnapshot
            storedSnapshot = snapshot
            return previousSnapshot
        }
        guard previousSnapshot != snapshot else { return }
        subject.send(snapshot)
    }
}

/// Carries each change of the live model to the snapshot reader — and to
/// anything else that has to hear of it at once, such as the Cocoa Bindings
/// proxy the old settings window will bind to.
///
/// Attached only to the model the store adopted; see `Settings.changeRelay`.
@MainActor
final class SettingsChangeRelay {
    let snapshotReader: SettingsSnapshotReader

    init(snapshotReader: SettingsSnapshotReader) {
        self.snapshotReader = snapshotReader
    }

    /// `snapshot` is the live model as it is after the write.
    func settingsDidChange(_ snapshot: SettingsSnapshot) {
        snapshotReader.replace(with: snapshot)
    }
}
