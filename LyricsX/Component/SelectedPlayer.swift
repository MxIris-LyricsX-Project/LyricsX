import Foundation
import MusicPlayer
import GenericID
import Combine

extension MusicPlayers {
    final class Selected: Agent {
        static let shared = MusicPlayers.Selected()

        private var defaultsObservation: DefaultsObservation?

        private var manualUpdateObservation: AnyCancellable?

        var manualUpdateInterval: TimeInterval = 1.0 {
            didSet {
                scheduleManualUpdate()
            }
        }

        /// The system-wide player can report `.stopped` for a state that is
        /// not final: when another app took the now-playing slot, the helper
        /// never sees the whitelisted app's own playback events, and the app
        /// can sit on an empty or stale state until something makes the slot
        /// change. A slow poll lets it recover on its own. Scriptable players
        /// keep stopping their poll when playback stops.
        private static let stoppedSystemWideUpdateInterval: TimeInterval = 5

        override init() {
            super.init()
            selectPlayer()
            scheduleManualUpdate()
            self.defaultsObservation = defaults.observe(keys: [.preferredPlayerIndex, .useSystemWideNowPlaying, .systemWideNowPlayingAppList]) { [weak self] in
                self?.selectPlayer()
            }
            self.manualUpdateObservation = playbackStateWillChange.sink { [weak self] state in
                // Apple Music can seek while paused without publishing a new
                // position. Keep the existing poll alive until playback stops.
                guard let self else { return }
                guard state == .stopped else {
                    self.scheduleManualUpdate()
                    return
                }
                // A stopped system-wide state may only mean the helper has not
                // seen the app's events, so keep asking at a slower pace
                // instead of treating it as final.
                if self.designatedPlayer is MusicPlayers.SystemMedia {
                    self.scheduleManualUpdate(interval: Self.stoppedSystemWideUpdateInterval)
                } else {
                    self.cancelManualUpdate()
                }
            }
        }

        private func selectPlayer() {
            let idx = defaults[.preferredPlayerIndex]
            if idx == -1 {
                if defaults[.useSystemWideNowPlaying] {
                    designatedPlayer = MusicPlayers.SystemMedia(allowsApplicationBundleIdentifiers: defaults[.systemWideNowPlayingAppList])
                } else {
                    let players = MusicPlayerName.scriptableCases.compactMap(MusicPlayers.Scriptable.init)
                    designatedPlayer = MusicPlayers.NowPlaying(players: players)
                }
            } else {
                designatedPlayer = MusicPlayerName(index: idx).flatMap(MusicPlayers.Scriptable.init)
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

        func scheduleManualUpdate(interval: TimeInterval? = nil) {
            manualUpdateSchedulingQueue.async { [self] in
                scheduleCanceller?.cancel()
                let effectiveInterval = interval ?? manualUpdateInterval
                guard effectiveInterval > 0 else { return }
                let pollQueue = DispatchQueue.global()
                let stride: DispatchQueue.SchedulerTimeType.Stride = .seconds(effectiveInterval)
                scheduleCanceller = pollQueue.schedule(
                    after: pollQueue.now.advanced(by: stride),
                    interval: stride,
                    tolerance: stride * 0.1,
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

extension MusicPlayers.Agent {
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

extension MusicPlayers.SystemMedia: Then {}
