import Foundation
import MusicPlayer
import Combine
import LyricsSettings
import LyricsUtilities

public extension MusicPlayers {
    final class Selected: Agent {
        public static let shared = MusicPlayers.Selected()

        @Dependency(\.settingsSnapshot) private var settingsSnapshot

        private var playerSettingsObservation: AnyCancellable?

        private var manualUpdateObservation: AnyCancellable?

        private let positionRecordStore = PlaybackPositionRecordStore()

        private var positionRecordObservation: AnyCancellable?

        public var manualUpdateInterval: TimeInterval = 1.0 {
            didSet {
                scheduleManualUpdate()
            }
        }

        public override init() {
            super.init()
            selectPlayer()
            scheduleManualUpdate()
            self.playerSettingsObservation = settingsSnapshot
                .changes(of: \.general.preferredPlayerIndex, \.lab.useSystemWideNowPlaying, \.lab.systemWideNowPlayingAppList)
                .sink { [weak self] in
                    self?.selectPlayer()
                }
            self.manualUpdateObservation = playbackStateWillChange.sink { [weak self] state in
                // Apple Music can seek while paused without publishing a new
                // position. Keep the existing poll alive until playback stops.
                if state != .stopped {
                    self?.scheduleManualUpdate()
                } else {
                    self?.cancelManualUpdate()
                }
            }
        }

        private func selectPlayer() {
            positionRecordObservation = nil
            let currentSettings = settingsSnapshot.current
            let preferredPlayerIndex = currentSettings.general.preferredPlayerIndex
            if preferredPlayerIndex == -1 {
                if currentSettings.lab.useSystemWideNowPlaying {
                    let systemMedia = MusicPlayers.SystemMedia(
                        allowsApplicationBundleIdentifiers: currentSettings.lab.systemWideNowPlayingAppList,
                        resuming: positionRecordStore.load()
                    )
                    positionRecordObservation = systemMedia?.positionRecordDidChange.sink { [positionRecordStore] in
                        positionRecordStore.save($0)
                    }
                    designatedPlayer = systemMedia
                } else {
                    let players = MusicPlayerName.scriptableCases.compactMap(MusicPlayers.Scriptable.init)
                    designatedPlayer = MusicPlayers.NowPlaying(players: players)
                }
            } else {
                designatedPlayer = MusicPlayerName(index: preferredPlayerIndex).flatMap(MusicPlayers.Scriptable.init)
            }
        }

        /// Only touched on `manualUpdateSchedulingQueue`.
        private var scheduleCanceller: Cancellable?

        /// Playback state changes arrive on the player update queue from
        /// scriptable players and on the main thread from the others and
        /// from switching players, and each of them replaces the poll. One
        /// serial queue keeps two of them from cancelling and replacing the
        /// same canceller at once, which could release it twice or leave two
        /// polls running.
        private let manualUpdateSchedulingQueue = DispatchQueue(label: "LyricsX.PlayerPollScheduling")

        public func scheduleManualUpdate() {
            manualUpdateSchedulingQueue.async { [self] in
                scheduleCanceller?.cancel()
                guard manualUpdateInterval > 0 else { return }
                let pollQueue = DispatchQueue.global()
                let interval: DispatchQueue.SchedulerTimeType.Stride = .seconds(manualUpdateInterval)
                scheduleCanceller = pollQueue.schedule(
                    after: pollQueue.now.advanced(by: interval),
                    interval: interval,
                    tolerance: interval * 0.1,
                    options: nil
                ) { [unowned self] in
                    designatedPlayer?.updatePlayerState()
                }
            }
        }

        private func cancelManualUpdate() {
            manualUpdateSchedulingQueue.async { [self] in
                scheduleCanceller?.cancel()
                scheduleCanceller = nil
            }
        }
    }
}

public extension MusicPlayers.Agent {
    /// The bundle identifier of the app the designated player plays its track
    /// in, looking through the agents that only pass another player's events
    /// on; `nil` when no player can be told.
    var currentPlayerBundleIdentifier: String? {
        playerBundleIdentifier(of: designatedPlayer)
    }
}

private func playerBundleIdentifier(of player: MusicPlayerProtocol?) -> String? {
    switch player {
    case let agent as MusicPlayers.Agent:
        return playerBundleIdentifier(of: agent.designatedPlayer)
    case let scriptable as MusicPlayers.Scriptable:
        return scriptable.playerBundleID
    case let systemMedia as MusicPlayers.SystemMedia:
        return systemMedia.playerBundleID
    default:
        return nil
    }
}
