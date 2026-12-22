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
            coordinator.recordAdjustment(offset, on: lyrics, trackIdentifier: "TRACK")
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

    /// The lyrics a translated copy replaced stay in the candidate pool and in
    /// the menu. Left at the offset they had, the next-candidate shortcut took
    /// them for other lyrics and saved them over the file, translations and all.
    @Test("the lyrics behind a translated copy follow its offset")
    func adjustingATranslatedCopyMovesTheOriginalToo() throws {
        let environment = try LyricsOffsetTestEnvironment()
        try ("[offset:200]\n" + originalText).write(to: environment.besideTrackURL, atomically: true, encoding: .utf8)
        try environment.withSettings(writesBackBesideTrack: true) {
            let coordinator = makeCoordinator(environment)
            let loaded = try display(environment, with: coordinator)
            let translated = Lyrics(
                lines: loaded.lyrics.lines,
                idTags: loaded.lyrics.idTags,
                metadata: loaded.lyrics.metadata
            )
            performOnLyricsDisplayQueue {
                coordinator.noteTranslatedCopy(translated, of: loaded.lyrics)
                translated.persist()
            }
            adjust(translated, to: 500, with: coordinator)

            let reselected = try display(environment, with: coordinator).lyrics
            #expect(displayTimes(of: reselected) == [9.5, 12])
            #expect(LyricsSearchCoordinator.candidates([loaded.lyrics], otherThan: reselected).isEmpty)
        }
    }

    /// The menu offers what it read last until it has read the sources again.
    @Test("choosing lyrics the menu already held shows the offset set since")
    func aCachedChoiceShowsTheLatestOffset() throws {
        let environment = try LyricsOffsetTestEnvironment()
        let song = FakeMusicSong(lyrics: originalText)
        try environment.withSettings {
            let coordinator = makeCoordinator(environment)
            let loaded = try display(environment, with: coordinator, song: song)
            adjust(loaded.lyrics, to: 200, with: coordinator)
            let translated = Lyrics(
                lines: loaded.lyrics.lines,
                idTags: loaded.lyrics.idTags,
                metadata: loaded.lyrics.metadata
            )
            performOnLyricsDisplayQueue { coordinator.noteTranslatedCopy(translated, of: loaded.lyrics) }
            adjust(translated, to: 0, with: coordinator)

            performOnLyricsDisplayQueue { coordinator.display(loaded, for: environment.track(embeddedIn: song)) }
            #expect(loaded.lyrics.offset == 0)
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
                coordinator.recordAdjustment(700, on: candidate, trackIdentifier: "TRACK")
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

    /// A translation arriving, or the lyrics being opened in an editor, saves
    /// them mid-song: the file's times then hold the offset so far, while the
    /// lyrics on screen keep their own times.
    @Test("an offset changed again after a save mid-song is kept whole", arguments: ["", "[offset:200]\n"])
    func adjustingAfterASaveKeepsTheWholeOffset(ownOffsetTag: String) throws {
        let environment = try LyricsOffsetTestEnvironment()
        try (ownOffsetTag + originalText).write(to: environment.besideTrackURL, atomically: true, encoding: .utf8)
        try environment.withSettings(writesBackBesideTrack: true) {
            let coordinator = makeCoordinator(environment)
            let loaded = try display(environment, with: coordinator)
            adjust(loaded.lyrics, to: 500, with: coordinator)
            performOnLyricsDisplayQueue { loaded.lyrics.persist() }
            adjust(loaded.lyrics, to: 700, with: coordinator)

            let reselected = try display(environment, with: coordinator)
            #expect(displayTimes(of: reselected.lyrics) == [9.3, 11.8])

            endTrack(reselected.lyrics, with: coordinator)
            #expect(try String(contentsOf: environment.besideTrackURL, encoding: .utf8) == "[00:09.300]Line\n[00:11.800]Next")
            #expect(rememberedOffsets(environment).isEmpty)
        }
    }

    @Test("back at what the file already holds, nothing is left to remember")
    func returningToTheSavedOffsetForgetsTheLaterOne() throws {
        let environment = try LyricsOffsetTestEnvironment()
        try originalText.write(to: environment.besideTrackURL, atomically: true, encoding: .utf8)
        try environment.withSettings(writesBackBesideTrack: true) {
            let coordinator = makeCoordinator(environment)
            let loaded = try display(environment, with: coordinator)
            adjust(loaded.lyrics, to: 500, with: coordinator)
            performOnLyricsDisplayQueue { loaded.lyrics.persist() }
            adjust(loaded.lyrics, to: 700, with: coordinator)
            adjust(loaded.lyrics, to: 500, with: coordinator)
            #expect(rememberedOffsets(environment).isEmpty)
        }
    }

    @Test("each of a track's sources keeps its own offset")
    func sourcesOfOneTrackDoNotShareAnOffset() throws {
        let environment = try LyricsOffsetTestEnvironment()
        let song = FakeMusicSong(lyrics: originalText)
        try "[00:09.000]File version".write(to: environment.besideTrackURL, atomically: true, encoding: .utf8)
        try environment.withSettings {
            let coordinator = makeCoordinator(environment)
            let track = environment.track(embeddedIn: song)
            func show(_ source: LocalLyricsSource) throws -> Lyrics {
                let loaded = try environment.choose(source, for: track)
                performOnLyricsDisplayQueue { coordinator.display(loaded, for: track) }
                return loaded.lyrics
            }
            try adjust(show(.embedded), to: 300, with: coordinator)
            try adjust(show(.file(environment.besideTrackURL)), to: 100, with: coordinator)

            #expect(try show(.embedded).offset == 300)
            #expect(try show(.file(environment.besideTrackURL)).offset == 100)
        }
    }

    /// The library copy of embedded lyrics has their very words and times.
    @Test("a copy with the same content keeps its own offset")
    func identicalSourcesDoNotShareAnOffset() throws {
        let environment = try LyricsOffsetTestEnvironment()
        let song = FakeMusicSong(lyrics: originalText)
        try environment.withSettings {
            let coordinator = makeCoordinator(environment)
            let track = environment.track(embeddedIn: song)
            func play(_ source: LocalLyricsSource, adjustingTo offset: Int? = nil) throws -> Lyrics {
                let lyrics = try environment.choose(source, for: track).loaded(on: coordinator, for: track)
                if let offset {
                    adjust(lyrics, to: offset, with: coordinator)
                }
                endTrack(lyrics, with: coordinator)
                return lyrics
            }
            let copyURL = try #require(try play(.embedded, adjustingTo: 300).metadata.localURL)
            #expect(try play(.file(copyURL)).offset == 300)
            _ = try play(.file(copyURL), adjustingTo: 0)

            #expect(try play(.file(copyURL)).offset == 0)
            #expect(try play(.embedded).offset == 300)
        }
    }

    /// Lyrics used from a search are saved at once, and from then on they are
    /// the library's like any other.
    @Test("an offset set on lyrics just saved from a search is remembered")
    func savedSearchResultsBecomeASource() throws {
        let environment = try LyricsOffsetTestEnvironment()
        let track = environment.track()
        try environment.withSettings {
            let coordinator = makeCoordinator(environment)
            let result = try #require(Lyrics("[offset:51]\n" + originalText))
            result.associateWithTrack(track)
            performOnLyricsDisplayQueue { result.persist() }
            adjust(result, to: 200, with: coordinator)

            #expect(try display(environment, with: coordinator).lyrics.offset == 200)
        }
    }

    /// Using a search result saves it over the library copy. With the same
    /// words and times it even looks like the copy the offset was set on.
    @Test("an offset is forgotten when other lyrics are saved over its file")
    func overwritingTheSourceForgetsItsOffset() throws {
        let environment = try LyricsOffsetTestEnvironment()
        func savedCandidate() throws {
            let candidate = try #require(Lyrics(originalText))
            candidate.associateWithTrack(environment.track())
            performOnLyricsDisplayQueue { candidate.persist() }
        }
        try environment.withSettings {
            let coordinator = makeCoordinator(environment)
            try savedCandidate()
            let loaded = try display(environment, with: coordinator)
            adjust(loaded.lyrics, to: 300, with: coordinator)
            try savedCandidate()

            #expect(try display(environment, with: coordinator).lyrics.offset == 0)
        }
    }

    /// The search panel can save over the library copy while other lyrics show,
    /// even for a track that has ended.
    @Test("an offset is forgotten when its file is saved over from elsewhere")
    func overwritingASourceNotOnScreenForgetsItsOffset() throws {
        let environment = try LyricsOffsetTestEnvironment()
        let song = FakeMusicSong(lyrics: originalText)
        try environment.withSettings {
            let coordinator = makeCoordinator(environment)
            let track = environment.track(embeddedIn: song)
            func save() throws -> URL {
                let result = try #require(Lyrics(originalText))
                result.associateWithTrack(track)
                performOnLyricsDisplayQueue { result.persist() }
                return try #require(result.metadata.localURL)
            }
            let copyURL = try save()
            let copy = try environment.choose(.file(copyURL), for: track).loaded(on: coordinator, for: track)
            adjust(copy, to: 300, with: coordinator)
            _ = try environment.choose(.embedded, for: track).loaded(on: coordinator, for: track)
            _ = try save()

            #expect(try environment.choose(.file(copyURL), for: track).loaded(on: coordinator, for: track).offset == 0)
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

private extension LoadedLocalLyrics {
    /// Its lyrics, put on screen.
    func loaded(on coordinator: TrackLyricsOffsetCoordinator, for track: MusicTrack) -> Lyrics {
        performOnLyricsDisplayQueue { coordinator.display(self, for: track) }
        return lyrics
    }
}
