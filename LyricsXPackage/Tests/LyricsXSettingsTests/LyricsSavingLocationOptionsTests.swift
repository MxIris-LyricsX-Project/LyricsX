import Foundation
import Testing
import LyricsXFoundation
import LyricsXSettings

// The General page's "Save lyrics in" menu: LyricsX's own folder, the folder
// the user chose (only while its bookmark resolves to one), and "Other…",
// which opens a folder panel. The stored value is the old pop-up's index,
// where every non-zero index means the chosen folder.

private let chosenFolderURL = URL(fileURLWithPath: "/Users/Shared/Lyrics", isDirectory: true)

@Test
func savingLocationOptionsShowTheUserFolderOnlyWithABookmark() {
    let withoutFolder = LyricsSavingLocationOptions(storedPopUpIndex: 0, customFolderURL: nil)
    let withFolder = LyricsSavingLocationOptions(storedPopUpIndex: 0, customFolderURL: chosenFolderURL)

    #expect(withoutFolder.options == [.lyricsXFolder, .otherFolder])
    #expect(withFolder.options == [.lyricsXFolder, .userFolder(chosenFolderURL), .otherFolder])
}

@Test(arguments: [1, 2, 3])
func aNonZeroIndexSelectsTheChosenFolder(storedPopUpIndex: Int) {
    let options = LyricsSavingLocationOptions(storedPopUpIndex: storedPopUpIndex, customFolderURL: chosenFolderURL)

    #expect(options.selectedOption == .userFolder(chosenFolderURL))
}

@Test
func indexZeroSelectsTheLyricsXFolderEvenWithAChosenFolder() {
    let options = LyricsSavingLocationOptions(storedPopUpIndex: 0, customFolderURL: chosenFolderURL)

    #expect(options.selectedOption == .lyricsXFolder)
}

/// Without a folder to save into, lyrics go to LyricsX's folder, so the menu
/// shows that rather than a row it does not have.
@Test(arguments: [1, 3])
func aChosenFolderThatIsGoneSelectsTheLyricsXFolder(storedPopUpIndex: Int) {
    let options = LyricsSavingLocationOptions(storedPopUpIndex: storedPopUpIndex, customFolderURL: nil)

    #expect(options.selectedOption == .lyricsXFolder)
}

@Test
func choosingAnOptionStoresItsIndex() {
    #expect(LyricsSavingLocationOptions.storedPopUpIndex(for: .lyricsXFolder) == 0)
    #expect(LyricsSavingLocationOptions.storedPopUpIndex(for: .userFolder(chosenFolderURL)) == 1)
    // "Other…" stores nothing until the panel returns a folder; the page then
    // stores the folder's bookmark and selects it as the user folder.
    #expect(LyricsSavingLocationOptions.storedPopUpIndex(for: .otherFolder) == nil)
}

/// The settings module carries its own copy of the index rule rather than
/// depend on `LyricsXFoundation`, where `LyricsSavingLocation(popUpIndex:)`
/// decides where lyrics are actually saved. The menu has to show that place.
@Test(arguments: [-1, 0, 1, 2, 3, 4], [nil, chosenFolderURL] as [URL?])
func theSelectedOptionIsWhereLyricsAreSaved(storedPopUpIndex: Int, customFolderURL: URL?) {
    let options = LyricsSavingLocationOptions(storedPopUpIndex: storedPopUpIndex, customFolderURL: customFolderURL)
    let savesInChosenFolder = LyricsSavingLocation(popUpIndex: storedPopUpIndex) == .customDirectory && customFolderURL != nil

    #expect(options.selectedOption == (savesInChosenFolder ? .userFolder(chosenFolderURL) : .lyricsXFolder))
}

/// Picking the row the menu shows again stores an index that saves in the
/// same place.
@Test(arguments: [nil, chosenFolderURL] as [URL?])
func everyOfferedFolderRoundTripsThroughItsIndex(customFolderURL: URL?) throws {
    let offered = LyricsSavingLocationOptions(storedPopUpIndex: 0, customFolderURL: customFolderURL).options

    for option in offered where option != .otherFolder {
        let storedPopUpIndex = try #require(LyricsSavingLocationOptions.storedPopUpIndex(for: option))
        let reopened = LyricsSavingLocationOptions(storedPopUpIndex: storedPopUpIndex, customFolderURL: customFolderURL)
        #expect(reopened.selectedOption == option)
    }
}
