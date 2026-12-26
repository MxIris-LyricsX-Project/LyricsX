import Combine
import Foundation
import LyricsFoundation
import LyricsUtilities
import MusicPlayer

/// Computes `currentLineIndex` and schedules line-transition timers on
/// `DispatchQueue.lyricsDisplay`, preserving pause positions and snapping
/// near track-end repeat-one wrap boundaries.
public final class LyricsLineSynchronizer {
    private var previousPlaybackState: PlaybackState?
    public private(set) var currentLineCheckSchedule: Cancellable?

    public init() {}

    /// Cancels any pending line-transition timer.
    public func cancelSchedule() {
        currentLineCheckSchedule?.cancel()
        currentLineCheckSchedule = nil
    }

    /// Handles a playback state update on `DispatchQueue.lyricsDisplay`.
    ///
    /// Returns `true` when the previous line index was intentionally preserved
    /// (for a zero-time pause report that carries no usable wallclock anchor).
    @discardableResult
    public func handlePlaybackStateChange(
        _ playbackState: PlaybackState,
        currentLyrics: Lyrics?,
        currentLineIndex: Int?,
        hasCurrentTrack: Bool,
        trackDuration: TimeInterval?,
        onLineIndexChanged: @escaping (Int?) -> Void,
        reschedule: @escaping () -> Void
    ) -> Bool {
        let shouldPreserveCurrentLine = currentLyrics != nil &&
            currentLineIndex != nil &&
            hasCurrentTrack &&
            LyricsPlaybackPositionPolicy.shouldPreserveCurrentLine(
                previousState: previousPlaybackState,
                newState: playbackState
            )
        previousPlaybackState = playbackState

        // The zero-time pause publish carries no usable anchor, so there is
        // nothing to reschedule against: drop the pending timer and leave
        // `currentLineIndex` where it is until a state with a real time arrives.
        if shouldPreserveCurrentLine {
            cancelSchedule()
            return true
        }
        scheduleCurrentLineCheck(
            playbackState: playbackState,
            currentLyrics: currentLyrics,
            currentLineIndex: currentLineIndex,
            trackDuration: trackDuration,
            onLineIndexChanged: onLineIndexChanged,
            reschedule: reschedule
        )
        return false
    }

    /// Evaluates the active line for `playbackState` and schedules the next
    /// check on `DispatchQueue.lyricsDisplay`.
    public func scheduleCurrentLineCheck(
        playbackState: PlaybackState,
        currentLyrics: Lyrics?,
        currentLineIndex: Int?,
        trackDuration: TimeInterval?,
        onLineIndexChanged: @escaping (Int?) -> Void,
        reschedule: @escaping () -> Void
    ) {
        currentLineCheckSchedule?.cancel()
        guard let lyrics = currentLyrics else {
            return
        }
        let playbackTime = playbackState.lyricsDisplayTime(trackDuration: trackDuration)
        let (index, next) = lyrics[playbackTime + lyrics.adjustedTimeDelay]
        if currentLineIndex != index {
            onLineIndexChanged(index)
        }
        let displayQueue = DispatchQueue.lyricsDisplay
        if let next, playbackState.isPlaying {
            let delay = max(0, lyrics.lines[next].position - playbackTime - lyrics.adjustedTimeDelay)
            currentLineCheckSchedule = displayQueue.schedule(
                after: displayQueue.now.advanced(by: .seconds(delay)),
                interval: .seconds(42),
                tolerance: .milliseconds(20)
            ) {
                reschedule()
            }
        } else if playbackState.isPlaying {
            // Past the last lyric line but still playing: keep a recovery edge
            // for missed state publishes, and snap the next check to the track
            // duration plus a short confirmation window when it is closer than
            // the regular polling interval.
            let nextCheckDelay = Self.lastLineCheckDelay(playbackTime: playbackTime, trackDuration: trackDuration)
            let tolerance: DispatchQueue.SchedulerTimeType.Stride = nextCheckDelay < 1 ? .milliseconds(20) : .milliseconds(100)
            currentLineCheckSchedule = displayQueue.schedule(
                after: displayQueue.now.advanced(by: .seconds(nextCheckDelay)),
                interval: .seconds(1),
                tolerance: tolerance
            ) {
                reschedule()
            }
        }
    }

    public static func lastLineCheckDelay(
        playbackTime: TimeInterval,
        trackDuration: TimeInterval?
    ) -> TimeInterval {
        guard playbackTime.isFinite,
              let trackDuration,
              trackDuration.isFinite,
              trackDuration > 0 else {
            return 1
        }
        let wrapCheckTime = trackDuration + PlaybackState.lyricsRepeatWrapGracePeriod
        guard wrapCheckTime > playbackTime else {
            return 1
        }
        return min(1, wrapCheckTime - playbackTime)
    }
}
