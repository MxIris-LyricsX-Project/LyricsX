import Combine
import CoreAudio
import Foundation
import LyricsFoundation
import LyricsSettings
import LyricsUtilities
import MusicPlayer

/// Follows the playback route — the app the current track plays in and the
/// device the system plays sound through — and the lyrics offset set for it,
/// which `Lyrics.adjustedOffset` adds to the lyrics' own offset and the
/// global one.
public final class PlaybackRouteLyricsOffsetController {
    public static let shared = PlaybackRouteLyricsOffsetController(observeSystemState: true, initialOffset: 0)

    /// Returns a lightweight, isolated controller with a fixed offset and no
    /// system player, `UserDefaults`, or Core Audio observers — suitable for
    /// unit tests via `withDependencies { $0.playbackRouteOffsets = .fixed(...) }`.
    public static func fixed(offset: Int = 0) -> PlaybackRouteLyricsOffsetController {
        PlaybackRouteLyricsOffsetController(observeSystemState: false, initialOffset: offset)
    }

    /// The bundle identifier of the app the current track plays in, or `nil`
    /// when no player can be told. Changes on the main queue.
    @Published public private(set) var currentPlayerBundleIdentifier: String?

    /// The device the system plays sound through. Changes on the main queue.
    @Published public private(set) var currentOutputDevice: AudioOutputDevice?

    /// Every offset set so far. Changes on the main queue.
    @Published public private(set) var offsets: PlaybackRouteLyricsOffsets

    /// Sends on the main queue whenever ``currentRouteOffset`` changes.
    public let currentRouteOffsetDidChange = PassthroughSubject<Void, Never>()

    private let currentRouteOffsetLock = NSLock()

    private var lockedCurrentRouteOffset = 0

    private var outputDeviceObserver: SystemDefaultAudioOutputDeviceObserver?

    private let persistsToUserDefaults: Bool

    private var cancelBag = Set<AnyCancellable>()

    private init(observeSystemState: Bool, initialOffset: Int) {
        persistsToUserDefaults = observeSystemState
        guard observeSystemState else {
            currentPlayerBundleIdentifier = nil
            currentOutputDevice = nil
            offsets = PlaybackRouteLyricsOffsets(storedData: nil)
            lockedCurrentRouteOffset = initialOffset
            return
        }

        currentPlayerBundleIdentifier = selectedPlayer.currentPlayerBundleIdentifier
        currentOutputDevice = AudioOutputDevice.systemDefault()
        offsets = PlaybackRouteLyricsOffsets(storedData: defaults[.playbackRouteLyricsOffsets])
        lockedCurrentRouteOffset = offsets.offset(for: currentRoute)

        // The handler runs on the main queue, after this initializer is done.
        outputDeviceObserver = SystemDefaultAudioOutputDeviceObserver(queue: .main) { [weak self] outputDevice in
            guard let self else { return }
            if outputDevice != self.currentOutputDevice {
                self.currentOutputDevice = outputDevice
            }
            self.updateCurrentRouteOffset()
        }

        // A new track can play in another app — the system-wide now-playing
        // player follows whichever app plays — and a new designated player
        // republishes its track, so the track covers both.
        selectedPlayer.currentTrackWillChange
            .signal()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in
                guard let self else { return }
                let playerBundleIdentifier = selectedPlayer.currentPlayerBundleIdentifier
                if playerBundleIdentifier != currentPlayerBundleIdentifier {
                    currentPlayerBundleIdentifier = playerBundleIdentifier
                }
                updateCurrentRouteOffset()
            }
            .store(in: &cancelBag)

        defaults.publisher(for: [.playbackRouteLyricsOffsets])
            .signal()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in
                guard let self else { return }
                let storedOffsets = PlaybackRouteLyricsOffsets(storedData: defaults[.playbackRouteLyricsOffsets])
                if storedOffsets != offsets {
                    offsets = storedOffsets
                }
                updateCurrentRouteOffset()
            }
            .store(in: &cancelBag)
    }

    /// The route the lyrics play through now, or `nil` while the player or
    /// the output device cannot be told.
    public var currentRoute: PlaybackRoute? {
        guard let currentPlayerBundleIdentifier, let currentOutputDevice else { return nil }
        return PlaybackRoute(
            playerBundleIdentifier: currentPlayerBundleIdentifier,
            outputDeviceIdentifier: currentOutputDevice.persistentIdentifier
        )
    }

    /// The offset set for the current route, in milliseconds; 0 when there is
    /// none. Safe to read from any thread: the lyrics displays read it on the
    /// lyrics display queue and on every frame.
    public var currentRouteOffset: Int {
        currentRouteOffsetLock.lock()
        defer { currentRouteOffsetLock.unlock() }
        return lockedCurrentRouteOffset
    }

    /// Sets the offset for `route`; 0 removes it. Call on the main queue.
    public func setOffset(_ offset: Int, for route: PlaybackRoute, playerName: String, outputDeviceName: String) {
        var newOffsets = offsets
        newOffsets.setOffset(offset, for: route, playerName: playerName, outputDeviceName: outputDeviceName)
        store(newOffsets)
    }

    /// Removes the offset set for `route`. Call on the main queue.
    public func removeOffset(for route: PlaybackRoute) {
        var newOffsets = offsets
        newOffsets.removeOffset(for: route)
        store(newOffsets)
    }

    /// Changes the offset of `route`'s entry, keeping the names stored with
    /// it; 0 removes it. Call on the main queue.
    public func changeOffset(ofEntryFor route: PlaybackRoute, to offset: Int) {
        var newOffsets = offsets
        newOffsets.changeOffset(ofEntryFor: route, to: offset)
        store(newOffsets)
    }

    /// Removes the offsets set for `routes`. Call on the main queue.
    public func removeOffsets(for routes: some Sequence<PlaybackRoute>) {
        var newOffsets = offsets
        newOffsets.removeOffsets(for: routes)
        store(newOffsets)
    }

    private func store(_ newOffsets: PlaybackRouteLyricsOffsets) {
        guard newOffsets != offsets else { return }
        offsets = newOffsets
        if persistsToUserDefaults {
            defaults[.playbackRouteLyricsOffsets] = newOffsets.storedData
        }
        updateCurrentRouteOffset()
    }

    private func updateCurrentRouteOffset() {
        let newOffset = offsets.offset(for: currentRoute)
        currentRouteOffsetLock.lock()
        let didChange = newOffset != lockedCurrentRouteOffset
        lockedCurrentRouteOffset = newOffset
        currentRouteOffsetLock.unlock()
        if didChange {
            currentRouteOffsetDidChange.send()
        }
    }
}

public extension Lyrics {
    /// The lyrics' own offset, plus the global one, plus the one set for the
    /// player and output device playing now — all in milliseconds, a
    /// positive offset showing the lyrics earlier.
    var adjustedOffset: Int {
        @Dependency(\.settingsSnapshot) var settingsSnapshot
        @Dependency(\.playbackRouteOffsets) var playbackRouteOffsets
        return offset + settingsSnapshot.current.general.globalLyricsOffset + playbackRouteOffsets.currentRouteOffset
    }

    var adjustedTimeDelay: TimeInterval {
        TimeInterval(adjustedOffset) / 1000
    }
}
