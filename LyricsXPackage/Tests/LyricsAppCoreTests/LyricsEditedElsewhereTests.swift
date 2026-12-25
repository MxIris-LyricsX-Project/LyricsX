import Foundation
import LyricsAppCore
import LyricsFoundation
import LyricsUtilities
import Testing

/// "Edit Lyrics" opens the file in TextEdit, where LyricsX never hears of the
/// save. Until the song is over it still holds the lyrics it read before, and
/// writing those would undo the user's work.
@Suite("Lyrics files edited outside LyricsX")
struct LyricsEditedElsewhereTests {
    enum Location: CaseIterable {
        case library, plainLRCInLibrary, besideTrack

        func fileURL(in environment: LyricsOffsetTestEnvironment) -> URL {
            switch self {
            case .library: environment.libraryFileURL
            case .plainLRCInLibrary: environment.libraryFileURL.deletingPathExtension().appendingPathExtension("lrc")
            case .besideTrack: environment.besideTrackURL
            }
        }
    }

    private let savedText = "[00:01.000]Mistaken line"
    private let editedText = "[00:01.000]Corrected line\n[00:05.000]Added line"

    private func write(_ text: String, to fileURL: URL) throws {
        try text.write(to: fileURL, atomically: true, encoding: .utf8)
    }

    private func contents(of fileURL: URL) throws -> String {
        try String(contentsOf: fileURL, encoding: .utf8)
    }

    /// Lyrics the automatic search found for the environment's track.
    private func makeFoundLyrics() throws -> Lyrics {
        let lyrics = try #require(Lyrics("[00:02.000]Found line"))
        lyrics.metadata.title = "Song"
        lyrics.metadata.artist = "Artist"
        return lyrics
    }

    @Test("a save after an offset change leaves the edited text alone", arguments: Location.allCases)
    func editsSurviveALaterSave(location: Location) throws {
        let environment = try LyricsOffsetTestEnvironment()
        let fileURL = location.fileURL(in: environment)
        try write(savedText, to: fileURL)
        try environment.withSettings(writesBackBesideTrack: true) {
            let lyrics = try environment.load(environment.track()).lyrics
            try write(editedText, to: fileURL)
            lyrics.offset = 500
            #expect(performOnLyricsDisplayQueue { lyrics.persist() } == false)

            #expect(try contents(of: fileURL) == editedText)
            let shownNextTime = try environment.load(environment.track()).lyrics
            #expect(shownNextTime.lines.map(\.content) == ["Corrected line", "Added line"])
        }
    }

    @Test("an edit made after LyricsX saved the file itself survives too")
    func editsAfterLyricsXSavedSurvive() throws {
        let environment = try LyricsOffsetTestEnvironment()
        try write(savedText, to: environment.libraryFileURL)
        try environment.withSettings {
            let lyrics = try environment.load(environment.track()).lyrics
            lyrics.markAsUserPicked(origin: .edit)
            #expect(performOnLyricsDisplayQueue { lyrics.persist() })
            try write(editedText, to: environment.libraryFileURL)

            // Choosing "Edit Lyrics" a second time saves again.
            #expect(performOnLyricsDisplayQueue { lyrics.persist() } == false)
            #expect(try contents(of: environment.libraryFileURL) == editedText)
        }
    }

    @Test("a late search result leaves lyrics typed into a new file alone", arguments: [
        "[00:03.000]Typed line",
        "Typed without times",
    ])
    func typedLyricsSurviveASearchResult(typedText: String) throws {
        let environment = try LyricsOffsetTestEnvironment()
        let fileText = Lyrics.userPickMarkLine(origin: .edit) + typedText
        try write(fileText, to: environment.libraryFileURL)
        try environment.withSettings {
            let foundLyrics = try makeFoundLyrics()
            #expect(performOnLyricsDisplayQueue { foundLyrics.persist() } == false)
            #expect(try contents(of: environment.libraryFileURL) == fileText)
        }
    }

    @Test("a new file nobody typed into gets the search result")
    func anUntouchedNewFileIsFilled() throws {
        let environment = try LyricsOffsetTestEnvironment()
        try write(Lyrics.userPickMarkLine(origin: .edit), to: environment.libraryFileURL)
        try environment.withSettings {
            let foundLyrics = try makeFoundLyrics()
            #expect(performOnLyricsDisplayQueue { foundLyrics.persist() })
            #expect(try contents(of: environment.libraryFileURL).contains("Found line"))
        }
    }

    @Test("lyrics the user picks replace the file, and going back to the first ones does too")
    func handPicksReplaceTheFile() throws {
        let environment = try LyricsOffsetTestEnvironment()
        try write(Lyrics.userPickMarkLine(origin: .edit) + savedText, to: environment.libraryFileURL)
        try environment.withSettings {
            let firstLyrics = try environment.load(environment.track()).lyrics
            let pickedLyrics = try makeFoundLyrics()
            pickedLyrics.markAsUserPicked(origin: .nextCandidate)
            #expect(performOnLyricsDisplayQueue { pickedLyrics.persist() })
            #expect(try contents(of: environment.libraryFileURL).contains("Found line"))

            firstLyrics.markAsUserPicked(origin: .nextCandidate)
            #expect(performOnLyricsDisplayQueue { firstLyrics.persist() })
            #expect(try contents(of: environment.libraryFileURL).contains("Mistaken line"))
        }
    }

    @Test("a file deleted meanwhile is written again")
    func aDeletedFileIsWrittenAgain() throws {
        let environment = try LyricsOffsetTestEnvironment()
        try write(savedText, to: environment.libraryFileURL)
        try environment.withSettings {
            let lyrics = try environment.load(environment.track()).lyrics
            try FileManager.default.removeItem(at: environment.libraryFileURL)
            #expect(performOnLyricsDisplayQueue { lyrics.persist() })
            #expect(try contents(of: environment.libraryFileURL).contains("Mistaken line"))
        }
    }

    /// Setting an offset shows the edited lyrics first, so that the offset is
    /// saved with them instead of being dropped.
    @Test("an edited file is read again, and an offset set then is saved with it")
    func anEditedFileIsReadAgain() throws {
        let environment = try LyricsOffsetTestEnvironment()
        try write(savedText, to: environment.libraryFileURL)
        try environment.withSettings {
            let lyrics = try environment.load(environment.track()).lyrics
            #expect(environment.library.lyricsEditedElsewhere(since: lyrics) == nil)

            try write(editedText, to: environment.libraryFileURL)
            let editedLyrics = try #require(environment.library.lyricsEditedElsewhere(since: lyrics)).lyrics
            #expect(editedLyrics.lines.map(\.content) == ["Corrected line", "Added line"])
            editedLyrics.offset = 500
            #expect(performOnLyricsDisplayQueue { editedLyrics.persist() })
            let shownNextTime = try environment.load(environment.track()).lyrics
            #expect(shownNextTime.lines.map(\.content) == ["Corrected line", "Added line"])
            #expect(shownNextTime.offset == 500)
        }
    }

    @Test("a file that no longer reads as lyrics, half typed say, is not shown")
    func aHalfTypedFileIsNotShown() throws {
        let environment = try LyricsOffsetTestEnvironment()
        try write(savedText, to: environment.libraryFileURL)
        try environment.withSettings {
            let lyrics = try environment.load(environment.track()).lyrics
            try write("Half typed", to: environment.libraryFileURL)
            #expect(environment.library.lyricsEditedElsewhere(since: lyrics) == nil)
            #expect(performOnLyricsDisplayQueue { lyrics.persist() } == false)
        }
    }

    /// The search can still show a result after the user typed lyrics into the
    /// new file, or on the next play when the typed text has no times.
    @Test("choosing \"Edit Lyrics\" over a search result opens the lyrics the user typed")
    func editingOpensTheTypedLyrics() throws {
        let environment = try LyricsOffsetTestEnvironment()
        let fileText = Lyrics.userPickMarkLine(origin: .edit) + "Typed without times"
        try write(fileText, to: environment.libraryFileURL)
        try environment.withSettings {
            let foundLyrics = try makeFoundLyrics()
            foundLyrics.metadata.needsPersist = true
            let editedFileURL = performOnLyricsDisplayQueue { foundLyrics.prepareForEditing() }
            #expect(editedFileURL?.standardizedFileURL == environment.libraryFileURL.standardizedFileURL)
            #expect(try contents(of: environment.libraryFileURL) == fileText)

            // Nor do the lyrics count as the user's pick on the next save.
            #expect(performOnLyricsDisplayQueue { foundLyrics.persist() } == false)
            #expect(try contents(of: environment.libraryFileURL) == fileText)
        }
    }

    @Test("choosing \"Edit Lyrics\" over a search result with no file yet saves and marks it")
    func editingSavesAResultWithoutAFile() throws {
        let environment = try LyricsOffsetTestEnvironment()
        try environment.withSettings {
            let foundLyrics = try makeFoundLyrics()
            foundLyrics.metadata.needsPersist = true
            let editedFileURL = performOnLyricsDisplayQueue { foundLyrics.prepareForEditing() }
            #expect(editedFileURL?.standardizedFileURL == environment.libraryFileURL.standardizedFileURL)
            #expect(try #require(Lyrics(contents(of: environment.libraryFileURL))).isUserPicked)
        }
    }

    @Test("typed lyrics saved in another encoding survive a search result")
    func typedLyricsInAnotherEncodingSurvive() throws {
        let environment = try LyricsOffsetTestEnvironment()
        let fileText = Lyrics.userPickMarkLine(origin: .edit) + "[00:03.000]输入的歌词"
        try fileText.write(to: environment.libraryFileURL, atomically: true, encoding: .utf16)
        try environment.withSettings {
            let foundLyrics = try makeFoundLyrics()
            #expect(performOnLyricsDisplayQueue { foundLyrics.persist() } == false)
            #expect(try String(contentsOf: environment.libraryFileURL, encoding: .utf16) == fileText)
        }
    }

    /// "Show in Finder" saves the lyrics on screen without marking them, and a
    /// better result of the same search can still take their place.
    @Test("an unmarked file edited since LyricsX saved it survives a later search result")
    func anEditedUnmarkedFileSurvivesALaterResult() throws {
        let environment = try LyricsOffsetTestEnvironment()
        try environment.withSettings {
            let firstResult = try makeFoundLyrics()
            #expect(performOnLyricsDisplayQueue { firstResult.persist() })
            try write(editedText, to: environment.libraryFileURL)
            let betterResult = try makeFoundLyrics()
            #expect(performOnLyricsDisplayQueue { betterResult.persist() } == false)
            #expect(try contents(of: environment.libraryFileURL) == editedText)
        }
    }

    /// Going through the candidates saves each one over the file.
    @Test("going on to the next candidate and back brings the edit back")
    func switchingCandidatesKeepsTheEdit() throws {
        let environment = try LyricsOffsetTestEnvironment()
        try write(savedText, to: environment.libraryFileURL)
        try environment.withSettings {
            let track = environment.track()
            let loadedLyrics = try environment.load(track).lyrics
            let foundLyrics = try makeFoundLyrics()
            var displayedLyrics: Lyrics? = loadedLyrics
            let coordinator = LyricsSearchCoordinator(
                userDefaults: environment.userDefaults,
                providerGroup: { LyricsProviders.Group() },
                currentTrack: { track },
                currentPlayerBundleIdentifier: { nil },
                currentLyrics: { displayedLyrics },
                setCurrentLyrics: { displayedLyrics = $0 }
            )
            coordinator.resetForTrackChange(newTrackIdentifier: track.id)
            coordinator.adoptCandidates([loadedLyrics, foundLyrics], selecting: loadedLyrics, for: track)

            try write(editedText, to: environment.libraryFileURL)
            let editedLyrics = try #require(environment.library.lyricsEditedElsewhere(since: loadedLyrics)).lyrics
            coordinator.replaceCandidateOnScreen(with: editedLyrics)
            displayedLyrics = editedLyrics

            coordinator.advanceToNextCandidate()
            #expect(displayedLyrics === foundLyrics)
            coordinator.advanceToNextCandidate()
            #expect(displayedLyrics === editedLyrics)
            #expect(try contents(of: environment.libraryFileURL).contains("Corrected line"))
        }
    }

    /// Both candidates have been saved to the file by now, so each knows a text
    /// of it that the edit has replaced.
    @Test("a candidate saved before can be picked again after the file was edited")
    func aSavedCandidateCanBePickedAgain() throws {
        let environment = try LyricsOffsetTestEnvironment()
        try write(savedText, to: environment.libraryFileURL)
        try environment.withSettings {
            let track = environment.track()
            let loadedLyrics = try environment.load(track).lyrics
            let foundLyrics = try makeFoundLyrics()
            var displayedLyrics: Lyrics? = loadedLyrics
            var rememberedSelectionCount = 0
            let coordinator = LyricsSearchCoordinator(
                userDefaults: environment.userDefaults,
                providerGroup: { LyricsProviders.Group() },
                currentTrack: { track },
                currentPlayerBundleIdentifier: { nil },
                currentLyrics: { displayedLyrics },
                setCurrentLyrics: { displayedLyrics = $0 },
                onRememberSelection: { _, _ in rememberedSelectionCount += 1 }
            )
            coordinator.resetForTrackChange(newTrackIdentifier: track.id)
            coordinator.adoptCandidates([loadedLyrics, foundLyrics], selecting: loadedLyrics, for: track)
            coordinator.advanceToNextCandidate()
            #expect(displayedLyrics === foundLyrics)

            try write(editedText, to: environment.libraryFileURL)
            let editedLyrics = try #require(environment.library.lyricsEditedElsewhere(since: foundLyrics)).lyrics
            coordinator.replaceCandidateOnScreen(with: editedLyrics)
            displayedLyrics = editedLyrics

            coordinator.advanceToNextCandidate()
            #expect(displayedLyrics === loadedLyrics)
            #expect(rememberedSelectionCount == 2)
            #expect(try contents(of: environment.libraryFileURL).contains("Mistaken line"))
            // The pick is what the file says now, so nothing takes its place.
            #expect(environment.library.lyricsEditedElsewhere(since: loadedLyrics) == nil)
        }
    }

    /// Select all and paste takes the mark on the first line along.
    @Test("lyrics pasted over the mark of a new file survive a search result", arguments: [
        "[00:03.000]Pasted line",
        "Pasted without times",
    ])
    func lyricsPastedOverTheMarkSurvive(pastedText: String) throws {
        let environment = try LyricsOffsetTestEnvironment()
        try environment.withSettings {
            let foundLyrics = try makeFoundLyrics()
            let destination = try #require(foundLyrics.persistDestination)
            let fileURL = try Lyrics.prepareNewFileForEditing(at: destination)
            try write(pastedText, to: fileURL)

            #expect(performOnLyricsDisplayQueue { foundLyrics.persist() } == false)
            #expect(try contents(of: fileURL) == pastedText)
        }
    }

    /// After a relaunch nothing is known of the file but what it says, and
    /// LyricsX itself only writes files it can read.
    @Test("a file that does not read as lyrics is the user's, whoever made it")
    func unreadableTextSurvives() throws {
        let environment = try LyricsOffsetTestEnvironment()
        try write("Typed without times", to: environment.libraryFileURL)
        try environment.withSettings {
            let foundLyrics = try makeFoundLyrics()
            #expect(performOnLyricsDisplayQueue { foundLyrics.persist() } == false)
            #expect(try contents(of: environment.libraryFileURL) == "Typed without times")
        }
    }

    /// Text that does not read as lyrics cannot be among the candidates, so
    /// no later switch could bring it back.
    @Test("the next candidate leaves text that does not read as lyrics alone")
    func switchingCandidatesLeavesUnreadableTextAlone() throws {
        let environment = try LyricsOffsetTestEnvironment()
        try environment.withSettings {
            let track = environment.track()
            let firstResult = try makeFoundLyrics()
            let secondResult = try #require(Lyrics("[00:02.000]Another line"))
            var displayedLyrics: Lyrics? = firstResult
            let coordinator = LyricsSearchCoordinator(
                userDefaults: environment.userDefaults,
                providerGroup: { LyricsProviders.Group() },
                currentTrack: { track },
                currentPlayerBundleIdentifier: { nil },
                currentLyrics: { displayedLyrics },
                setCurrentLyrics: { displayedLyrics = $0 }
            )
            coordinator.resetForTrackChange(newTrackIdentifier: track.id)
            coordinator.adoptCandidates([firstResult, secondResult], selecting: firstResult, for: track)
            let fileText = Lyrics.userPickMarkLine(origin: .edit) + "Typed without times"
            try write(fileText, to: environment.libraryFileURL)

            coordinator.advanceToNextCandidate()
            #expect(displayedLyrics === secondResult)
            #expect(try contents(of: environment.libraryFileURL) == fileText)

            // Nor does the save at the end of the song replace it.
            #expect(performOnLyricsDisplayQueue { secondResult.persist() } == false)
            #expect(try contents(of: environment.libraryFileURL) == fileText)
        }
    }
}
