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

    /// Nothing on subscribing, then one signal for each write that changes
    /// any of the values at `keyPath`, sent on the thread that wrote it (the
    /// main thread) — for code that redoes one thing whichever of several
    /// preferences changed, as GenericID's publisher for a list of keys did.
    public func changes<each Value: Equatable>(of keyPath: repeat KeyPath<SettingsSnapshot, each Value>) -> AnyPublisher<Void, Never> {
        var valueComparisons: [(SettingsSnapshot, SettingsSnapshot) -> Bool] = []
        for watchedKeyPath in repeat each keyPath {
            valueComparisons.append(Self.valueComparison(for: watchedKeyPath))
        }
        return subject
            .removeDuplicates { previousSnapshot, nextSnapshot in
                valueComparisons.allSatisfy { valuesAreEqual in valuesAreEqual(previousSnapshot, nextSnapshot) }
            }
            .dropFirst()
            .map { _ in }
            .eraseToAnyPublisher()
    }

    /// One signal each time a lyrics source is switched on or off. The app
    /// rebuilds its lyrics manager from it, because a source switched off is
    /// never created for the search; reordering sources sends nothing, since
    /// ranking reads the order each time it compares two candidates.
    public var lyricsSourceSwitchChanges: AnyPublisher<Void, Never> {
        changes(of: \.lyricsSources.disabledLyricsSources)
    }

    /// Whether launching and quitting with the player is on, each time it
    /// changes — nothing on subscribing. The app registers its helper as a
    /// login item, or unregisters it, from each value, so the login item
    /// follows the setting whatever writes it: the switch, or a preferred
    /// player that turns it off.
    public var launchAndQuitWithPlayerChanges: AnyPublisher<Bool, Never> {
        publisher(for: \.general.launchAndQuitWithPlayer)
            .dropFirst()
            .eraseToAnyPublisher()
    }

    private static func valueComparison<Value: Equatable>(
        for keyPath: KeyPath<SettingsSnapshot, Value>
    ) -> (SettingsSnapshot, SettingsSnapshot) -> Bool {
        { firstSnapshot, secondSnapshot in
            firstSnapshot[keyPath: keyPath] == secondSnapshot[keyPath: keyPath]
        }
    }

    /// Stores `snapshot`, then tells the publishers: a subscriber reading
    /// ``current`` from its handler sees the value it was sent.
    ///
    /// - Returns: the snapshot it replaced.
    @discardableResult
    func replace(with snapshot: SettingsSnapshot) -> SettingsSnapshot {
        let previousSnapshot = state.withLock { storedSnapshot in
            let previousSnapshot = storedSnapshot
            storedSnapshot = snapshot
            return previousSnapshot
        }
        if previousSnapshot != snapshot {
            subject.send(snapshot)
        }
        return previousSnapshot
    }
}

/// Carries each change of the live model to the snapshot reader, and then to
/// the Cocoa Bindings proxy the old settings window binds to.
///
/// Attached only to the model the store adopted; see `Settings.changeRelay`.
@MainActor
final class SettingsChangeRelay {
    let snapshotReader: SettingsSnapshotReader

    let bindingValues: SettingsBindingValues

    init(snapshotReader: SettingsSnapshotReader, bindingValues: SettingsBindingValues) {
        self.snapshotReader = snapshotReader
        self.bindingValues = bindingValues
    }

    /// `snapshot` is the live model as it is after the write.
    ///
    /// In this order: the snapshot reader stores it, its publishers send it,
    /// and only then do the bindings hear of it — so a binding, or a
    /// subscriber a control's change sets off, reads the new value wherever it
    /// looks.
    func settingsDidChange(_ snapshot: SettingsSnapshot) {
        let previousSnapshot = snapshotReader.replace(with: snapshot)
        guard previousSnapshot != snapshot else { return }
        bindingValues.snapshotDidChange(from: previousSnapshot, to: snapshot)
    }
}
