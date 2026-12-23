import Dependencies
import Foundation
@testable import LyricsAppCore
@testable import LyricsSettings
import LyricsUtilities
import Testing

/// swift-dependencies computes a live value while holding one lock for every
/// dependency, and code on `DispatchQueue.lyricsDisplay` takes that lock each
/// time it reads a setting. A live value that waits for the queue while it is
/// being created therefore hangs the app at launch: the main thread holds the
/// lock and waits for the queue, the queue waits for the lock.
///
/// Each test runs in a process of its own, because a deadlock cannot be undone
/// and would take the other tests with it.
@Suite("Playback coordinator at launch")
struct LyricsPlaybackLaunchTests {
    @Test("launching resolves and starts the playback coordinator without a deadlock")
    func launchStartsPlaybackCoordinator() async {
        await #expect(processExitsWith: .success) {
            LaunchTestProcess.prepare()
            await MainActor.run {
                withDependencies {
                    $0.context = .live
                } operation: {
                    @Dependency(\.lyricsPlayback) var lyricsPlayback
                    lyricsPlayback.start()
                }
                // Returns once the queue has handled the track `start()` sent it.
                performOnLyricsDisplayQueue {}
            }
        }
    }

    @Test("no live value waits for the lyrics display queue while it is created")
    func liveValuesDoNotWaitForLyricsDisplayQueue() async {
        await #expect(processExitsWith: .success) {
            LaunchTestProcess.prepare()
            // Keeps the queue busy until the process ends.
            DispatchQueue.lyricsDisplay.async {
                DispatchSemaphore(value: 0).wait()
            }
            await MainActor.run {
                withDependencies {
                    $0.context = .live
                } operation: {
                    @Dependency(\.playbackRouteOffsets) var playbackRouteOffsets
                    @Dependency(\.artworkSimilarityScorer) var artworkSimilarityScorer
                    @Dependency(\.lyricsPlayback) var lyricsPlayback
                    @Dependency(\.lyricsProviders) var lyricsProviders
                    _ = (playbackRouteOffsets, artworkSimilarityScorer, lyricsPlayback, lyricsProviders)
                }
            }
        }
    }
}

private enum LaunchTestProcess {
    /// Seconds the process may take before it counts as hung. Creating the
    /// live values takes milliseconds.
    private static let hangTimeout: TimeInterval = 10

    /// Points the live runtime away from the user's data and players, and ends
    /// the process with a failure should it hang.
    static func prepare() {
        // Not `exit`, which runs handlers that could wait on the hung threads.
        DispatchQueue.global().asyncAfter(deadline: .now() + hangTimeout) {
            _exit(EXIT_FAILURE)
        }
        LyricsAppRuntime.configure(
            configuration: LyricsAppConfiguration(
                bundleIdentifier: "test.launch.LyricsX",
                groupIdentifier: "test.group.launch",
                sharedSuiteName: "test.suite.launch",
                helperIdentifier: "test.helper.launch",
                errorDomain: "test.launch.LyricsX"
            ),
            environment: LyricsAppEnvironment()
        )
        // An index no player has: no real player is asked for its track, and
        // the "no track" it stands for still reaches the coordinator the
        // moment it subscribes.
        var snapshot = SettingsSnapshot()
        snapshot.general.preferredPlayerIndex = 99
        SettingsSnapshotReader.live.replace(with: snapshot)
    }
}
