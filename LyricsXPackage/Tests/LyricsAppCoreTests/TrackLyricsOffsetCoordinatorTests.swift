import Foundation
import LyricsAppCore
import LyricsFoundation
import LyricsUtilities
import MusicPlayer
import Testing

/// What the user sees across plays of one song: adjust the offset, let the
/// track end, load its lyrics again.
@Suite("Remembering a track's lyrics offset")
struct TrackLyricsOffsetCoordinatorTests {
    private let originalText = "[00:10.000]Line\n[00:12.500]Next"

    private func makeCoordinator(
        _ environment: LyricsOffsetTestEnvironment,
        writer: MusicLyricsWriter? = nil
    ) -> TrackLyricsOffsetCoordinator {
        TrackLyricsOffsetCoordinator(
            musicWriter: writer ?? MusicLyricsWriter(
                userDefaults: environment.userDefaults,
                lyricsField: { _ in nil },
                musicIsRunning: { true }
            ),
            userDefaults: environment.userDefaults,
            activePlayerName: { .appleMusic }
        )
    }

    /// Puts the track's lyrics on screen, as the start of a track does.
    private func display(
        _ environment: LyricsOffsetTestEnvironment,
        with coordinator: TrackLyricsOffsetCoordinator,
        song: FakeMusicSong? = nil
    ) throws -> LoadedLocalLyrics {
        let track = environment.track(embeddedIn: song)
        let loaded = try environment.load(track)
        performOnLyricsDisplayQueue { coordinator.display(loaded, for: track) }
        return loaded
    }

    private func adjust(_ lyrics: Lyrics, to offset: Int, with coordinator: TrackLyricsOffsetCoordinator) {
        performOnLyricsDisplayQueue {
            lyrics.offset = offset
            lyrics.metadata.needsPersist = true
            coordinator.recordAdjustment(offset, on: lyrics)
        }
    }

    /// What the end of a track does with the lyrics on screen.
    private func endTrack(_ lyrics: Lyrics?, with coordinator: TrackLyricsOffsetCoordinator) {
        performOnLyricsDisplayQueue {
            if lyrics?.metadata.needsPersist == true {
                lyrics?.persist()
            }
            coordinator.finishTrack(displaying: lyrics)
        }
    }

    /// When each line shows, in seconds.
    private func displayTimes(of lyrics: Lyrics) -> [TimeInterval] {
        lyrics.lines.map { $0.position - lyrics.timeDelay }
    }

    private func rememberedOffsets(_ environment: LyricsOffsetTestEnvironment) -> [String: String] {
        environment.userDefaults[.trackLyricsOffsets]
    }

    @Test("lyrics beside the track show at the adjusted times next time", arguments: [true, false])
    func besideTrackOffsetSurvivesReload(writesBack: Bool) throws {
        let environment = try LyricsOffsetTestEnvironment()
        try originalText.write(to: environment.besideTrackURL, atomically: true, encoding: .utf8)
        try environment.withSettings(writesBackBesideTrack: writesBack) {
            let coordinator = makeCoordinator(environment)
            let loaded = try display(environment, with: coordinator)
            adjust(loaded.lyrics, to: 300, with: coordinator)
            endTrack(loaded.lyrics, with: coordinator)

            let reloaded = try display(environment, with: coordinator)
            #expect(displayTimes(of: reloaded.lyrics) == [9.7, 12.2])

            let fileText = try String(contentsOf: environment.besideTrackURL, encoding: .utf8)
            if writesBack {
                #expect(fileText == "[00:09.700]Line\n[00:12.200]Next")
                #expect(rememberedOffsets(environment).isEmpty, "the file holds it now")
            } else {
                #expect(fileText == originalText)
                #expect(rememberedOffsets(environment).count == 1)
            }
        }
    }

    @Test("embedded lyrics keep the offset while writing back to Music is off")
    func embeddedOffsetSurvivesReload() throws {
        let environment = try LyricsOffsetTestEnvironment()
        let song = FakeMusicSong(lyrics: originalText)
        try environment.withSettings {
            let coordinator = makeCoordinator(environment)
            let loaded = try display(environment, with: coordinator, song: song)
            adjust(loaded.lyrics, to: -400, with: coordinator)
            endTrack(loaded.lyrics, with: coordinator)

            #expect(song.lyrics == originalText)
            #expect(try display(environment, with: coordinator, song: song).lyrics.offset == -400)
        }
    }

    @Test("other lyrics in the same place start from their own offset")
    func replacedLyricsStartAfresh() throws {
        let environment = try LyricsOffsetTestEnvironment()
        let song = FakeMusicSong(lyrics: originalText)
        try environment.withSettings {
            let coordinator = makeCoordinator(environment)
            let loaded = try display(environment, with: coordinator, song: song)
            adjust(loaded.lyrics, to: -400, with: coordinator)
            endTrack(loaded.lyrics, with: coordinator)

            song.lyrics = "[00:11.000]Corrected"
            #expect(try display(environment, with: coordinator, song: song).lyrics.offset == 0)
        }
    }

    @Test("an adjustment made on a translated copy belongs to the source it came from")
    func translatedCopyKeepsTheSource() throws {
        let environment = try LyricsOffsetTestEnvironment()
        let song = FakeMusicSong(lyrics: originalText)
        try environment.withSettings {
            let coordinator = makeCoordinator(environment)
            let loaded = try display(environment, with: coordinator, song: song)
            let translated = Lyrics(
                lines: loaded.lyrics.lines,
                idTags: loaded.lyrics.idTags,
                metadata: loaded.lyrics.metadata
            )
            performOnLyricsDisplayQueue {
                coordinator.noteTranslatedCopy(translated, of: loaded.lyrics)
                translated.persist()
            }
            adjust(translated, to: 200, with: coordinator)
            endTrack(translated, with: coordinator)

            #expect(try display(environment, with: coordinator, song: song).lyrics.offset == 200)
        }
    }

    @Test("lyrics that replaced the local ones are not remembered for them")
    func otherCandidatesAreNotRecorded() throws {
        let environment = try LyricsOffsetTestEnvironment()
        let song = FakeMusicSong(lyrics: originalText)
        try environment.withSettings {
            let coordinator = makeCoordinator(environment)
            _ = try display(environment, with: coordinator, song: song)
            let candidate = try #require(Lyrics("[00:10.000]Another version"))
            performOnLyricsDisplayQueue {
                candidate.offset = 700
                coordinator.recordAdjustment(700, on: candidate)
            }
            #expect(rememberedOffsets(environment).isEmpty)
            #expect(try display(environment, with: coordinator, song: song).lyrics.offset == 0)
        }
    }

    /// The menu reads every source again when it opens, so coming back to
    /// lyrics means loading them anew before their offset was ever saved.
    @Test("coming back to lyrics before the track ended keeps their offset", arguments: [true, false])
    func reselectingKeepsAnUnsavedOffset(writesBack: Bool) throws {
        let environment = try LyricsOffsetTestEnvironment()
        try originalText.write(to: environment.besideTrackURL, atomically: true, encoding: .utf8)
        try environment.withSettings(writesBackBesideTrack: writesBack) {
            let coordinator = makeCoordinator(environment)
            let loaded = try display(environment, with: coordinator)
            adjust(loaded.lyrics, to: 300, with: coordinator)

            let reselected = try display(environment, with: coordinator)
            #expect(reselected.lyrics.offset == 300)
            // Still to be written into the file, where that is allowed.
            #expect(reselected.lyrics.metadata.needsPersist == writesBack)
        }
    }

    @Test("going back to the source's own offset forgets the adjustment")
    func returningToTheSourceOffsetForgetsIt() throws {
        let environment = try LyricsOffsetTestEnvironment()
        try ("[offset:100]\n" + originalText).write(to: environment.besideTrackURL, atomically: true, encoding: .utf8)
        try environment.withSettings {
            let coordinator = makeCoordinator(environment)
            let loaded = try display(environment, with: coordinator)
            adjust(loaded.lyrics, to: 300, with: coordinator)
            #expect(rememberedOffsets(environment).count == 1)
            adjust(loaded.lyrics, to: 100, with: coordinator)
            #expect(rememberedOffsets(environment).isEmpty)
        }
    }
}
