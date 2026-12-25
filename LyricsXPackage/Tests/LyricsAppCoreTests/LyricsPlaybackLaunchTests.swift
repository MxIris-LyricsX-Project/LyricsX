import Dependencies
import Foundation
@testable import LyricsAppCore
@testable import LyricsSettings
import LyricsFoundation
import LyricsUtilities
import MusicPlayer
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

    /// A search asks the sources there are when it starts. The song playing at
    /// launch is searched for at once, and used to find none.
    @Test("the lyrics sources are there before the song playing at launch is searched for")
    func launchInstallsSourcesBeforeSearching() async {
        await #expect(processExitsWith: .success) {
            LaunchTestProcess.prepare()
            await MainActor.run {
                withDependencies {
                    $0.context = .live
                } operation: {
                    @Dependency(\.lyricsPlayback) var lyricsPlayback
                    lyricsPlayback.start()
                    // Searches run on the main actor, so none has started yet.
                    let group = lyricsPlayback.providers.lyricsManager as? LyricsProviders.Group
                    precondition(group?.providers.isEmpty == false, "a search started now would ask no source")
                }
            }
        }
    }

    /// Reading a song's lyrics asks Music and waits for the answer; Debug
    /// builds trap when that happens on the main thread.
    @Test("the lyrics embedded in the song playing at launch are read off the main thread")
    func launchReadsEmbeddedLyricsOffTheMainThread() async {
        await #expect(processExitsWith: .success) {
            LaunchTestProcess.prepare(loadsLyricsBesideTrack: true)
            await MainActor.run {
                withDependencies {
                    $0.context = .live
                } operation: {
                    let song = FakeMusicSong(lyrics: "[00:01.000]Embedded line")
                    selectedPlayer.designatedPlayer = FakeMusicPlayer(
                        track: MusicTrack(id: "TRACK", title: "Song", album: nil, artist: "Artist", originalTrack: song)
                    )
                    @Dependency(\.lyricsPlayback) var lyricsPlayback
                    lyricsPlayback.start()
                    performOnLyricsDisplayQueue {}
                    precondition(lyricsPlayback.currentLyrics?.lines.first?.content == "Embedded line")
                    performOnLyricsDisplayQueue { lyricsPlayback.retireWidgetSnapshot() }
                }
            }
        }
    }

    /// The menu's "Write Lyrics to iTunes" takes the playing song and the
    /// lyrics on screen. Right after a song change the second still belong to
    /// the song before.
    @Test("lyrics on screen are never taken for those of the song that just started")
    func lyricsOfThePreviousSongAreNotTakenForTheNextOnes() async {
        await #expect(processExitsWith: .success) {
            LaunchTestProcess.prepare()
            await MainActor.run {
                withDependencies {
                    $0.context = .live
                } operation: {
                    // No source, so that nothing is searched for online.
                    var snapshot = SettingsSnapshotReader.live.current
                    snapshot.lyricsSources.disabledLyricsSources = LyricsProviders.ServiceID.allCases.map(\.rawValue)
                    SettingsSnapshotReader.live.replace(with: snapshot)
                    let firstTrack = MusicTrack(id: "FIRST", title: "First", album: nil, artist: "Artist")
                    let secondTrack = MusicTrack(id: "SECOND", title: "Second", album: nil, artist: "Artist")
                    let player = FakeMusicPlayer(track: firstTrack)
                    selectedPlayer.designatedPlayer = player
                    @Dependency(\.lyricsPlayback) var lyricsPlayback
                    lyricsPlayback.start()
                    performOnLyricsDisplayQueue {
                        lyricsPlayback.currentLyrics = Lyrics("[00:01.000]First song's line")
                    }
                    precondition(lyricsPlayback.lyricsOnScreen(for: firstTrack) != nil)

                    // The queue that handles song changes is busy when the next song starts.
                    DispatchQueue.lyricsDisplay.async { Thread.sleep(forTimeInterval: 0.3) }
                    player.currentTrack = secondTrack
                    let lyrics = lyricsPlayback.lyricsOnScreen(for: secondTrack)
                    precondition(lyrics?.lines.first?.content != "First song's line")

                    // Nor the other way round, for a write that is late.
                    performOnLyricsDisplayQueue {
                        lyricsPlayback.currentLyrics = Lyrics("[00:01.000]Second song's line")
                    }
                    precondition(lyricsPlayback.lyricsOnScreen(for: secondTrack) != nil)
                    precondition(lyricsPlayback.lyricsOnScreen(for: firstTrack) == nil)
                    performOnLyricsDisplayQueue { lyricsPlayback.retireWidgetSnapshot() }
                }
            }
        }
    }

    /// The coordinator looks at the file before it changes the offset or goes
    /// on to the next candidate, both of which save lyrics over it.
    @Test("lyrics edited in another app come on screen before an offset or a candidate replaces them")
    func editedLyricsAreShownBeforeTheyWouldBeReplaced() async {
        await #expect(processExitsWith: .success) {
            let environment = try LyricsOffsetTestEnvironment()
            try "[00:01.000]Mistaken line".write(to: environment.libraryFileURL, atomically: true, encoding: .utf8)
            LaunchTestProcess.prepare(libraryFolderURL: environment.libraryFolderURL)
            try await MainActor.run {
                try withDependencies {
                    $0.context = .live
                } operation: {
                    selectedPlayer.designatedPlayer = FakeMusicPlayer(track: environment.track())
                    @Dependency(\.lyricsPlayback) var lyricsPlayback
                    func shownLine() -> String? {
                        performOnLyricsDisplayQueue { lyricsPlayback.currentLyrics?.lines.first?.content }
                    }
                    lyricsPlayback.start()
                    precondition(shownLine() == "Mistaken line")

                    try "[00:01.000]Corrected line".write(to: environment.libraryFileURL, atomically: true, encoding: .utf8)
                    lyricsPlayback.lyricsOffset = 500
                    precondition(shownLine() == "Corrected line")
                    precondition(lyricsPlayback.lyricsOffset == 500)

                    try "[00:01.000]Corrected again".write(to: environment.libraryFileURL, atomically: true, encoding: .utf8)
                    lyricsPlayback.advanceToNextLyricsCandidate()
                    precondition(shownLine() == "Corrected again")
                    performOnLyricsDisplayQueue { lyricsPlayback.retireWidgetSnapshot() }
                }
            }
        }
    }

    /// Lyrics typed into the file "Edit Lyrics" made are not on screen before
    /// the next play. The next candidate goes over that file.
    @Test("lyrics just typed for a song without any are among its candidates")
    func typedLyricsAreAmongTheCandidates() async {
        await #expect(processExitsWith: .success) {
            let environment = try LyricsOffsetTestEnvironment()
            LaunchTestProcess.prepare(libraryFolderURL: environment.libraryFolderURL)
            try await MainActor.run {
                try withDependencies {
                    $0.context = .live
                } operation: {
                    selectedPlayer.designatedPlayer = FakeMusicPlayer(track: environment.track())
                    @Dependency(\.lyricsPlayback) var lyricsPlayback
                    lyricsPlayback.start()
                    performOnLyricsDisplayQueue {}
                    precondition(lyricsPlayback.currentLyrics == nil)

                    let typedText = Lyrics.userPickMarkLine(origin: .edit) + "[00:01.000]Typed line"
                    try typedText.write(to: environment.libraryFileURL, atomically: true, encoding: .utf8)
                    lyricsPlayback.advanceToNextLyricsCandidate()
                    precondition(lyricsPlayback.search.candidatePool.contains { $0.lines.first?.content == "Typed line" })
                    performOnLyricsDisplayQueue { lyricsPlayback.retireWidgetSnapshot() }
                }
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
    static func prepare(loadsLyricsBesideTrack: Bool = false, libraryFolderURL: URL? = nil) {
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
        snapshot.general.loadLyricsBesideTrack = loadsLyricsBesideTrack
        if let libraryFolderURL {
            // Songs are looked for in this folder, and nowhere online.
            guard (try? LyricsSavingLocationOptions.chooseOtherFolder(libraryFolderURL, in: &snapshot.general)) != nil else {
                preconditionFailure("the library folder could not be chosen")
            }
            snapshot.lyricsSources.disabledLyricsSources = LyricsProviders.ServiceID.allCases.map(\.rawValue)
        }
        SettingsSnapshotReader.live.replace(with: snapshot)
    }
}
