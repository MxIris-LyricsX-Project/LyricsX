import Foundation
import Testing
import UIFoundationSettings
@testable import LyricsSettings

// The Filter page edits its keywords in a `FilterKeywordList` and writes what
// the list stores after every edit; the old pane wrote only when it closed, so
// the lyrics on screen kept the old filter while the user edited. Reset puts
// back the keywords the app ships with and leaves the switch alone.

@MainActor
private func makeSettings() -> SettingsAccess {
    SettingsAccess(store: SettingsStore(defaultValue: Settings(), storage: InMemorySettingsStorage(), autoSaveDelay: .seconds(60)))
}

/// What the page does after each edit of its list: write the list's keywords
/// when they differ from the stored ones.
@MainActor
private func saveEdits(of keywordList: FilterKeywordList, to settings: SettingsAccess) {
    if let keywords = keywordList.keywordsToStore(over: settings.filter.lyricsFilterKeys) {
        settings.filter.lyricsFilterKeys = keywords
    }
}

@Test @MainActor
func filterKeywordEditsSaveImmediately() throws {
    let settings = makeSettings()
    settings.filter.lyricsFilterKeys = ["作词", "作曲"]
    var keywordList = FilterKeywordList(keywords: settings.filter.lyricsFilterKeys)
    var publishedKeywords: [[String]] = []
    let cancellable = settings.snapshot.publisher(for: \.filter.lyricsFilterKeys)
        .sink { publishedKeywords.append($0) }

    // Typing into a row.
    keywordList.rows[0].keyword = "作詞 "
    saveEdits(of: keywordList, to: settings)
    #expect(settings.filter.lyricsFilterKeys == ["作詞", "作曲"])
    #expect(settings.snapshot.current.filter.lyricsFilterKeys == ["作詞", "作曲"])

    // + adds a blank row, which stores nothing until it is typed into.
    let addedRowIdentifier = keywordList.appendBlankRow()
    #expect(keywordList.rows.map(\.keyword) == ["作詞 ", "作曲", ""])
    #expect(keywordList.keywordsToStore(over: settings.filter.lyricsFilterKeys) == nil)
    let addedRowIndex = try #require(keywordList.rows.firstIndex { $0.id == addedRowIdentifier })
    keywordList.rows[addedRowIndex].keyword = "/\\d{8}"
    saveEdits(of: keywordList, to: settings)
    #expect(settings.snapshot.current.filter.lyricsFilterKeys == ["作詞", "作曲", "/\\d{8}"])

    // − removes the row.
    keywordList.removeRows(withIdentifiers: [keywordList.rows[1].id])
    saveEdits(of: keywordList, to: settings)
    #expect(settings.snapshot.current.filter.lyricsFilterKeys == ["作詞", "/\\d{8}"])

    // The lyrics filter subscribes to the snapshot: it saw each edit as it
    // was written, and nothing for the blank row.
    #expect(publishedKeywords == [
        ["作词", "作曲"],
        ["作詞", "作曲"],
        ["作詞", "作曲", "/\\d{8}"],
        ["作詞", "/\\d{8}"],
    ])
    cancellable.cancel()
}

@Test @MainActor
func resetRestoresTheDefaultKeywords() {
    let settings = makeSettings()
    settings.filter.lyricsFilterEnabled = false
    settings.filter.lyricsFilterKeys = ["作词"]
    var keywordList = FilterKeywordList(keywords: settings.filter.lyricsFilterKeys)
    _ = keywordList.appendBlankRow()

    keywordList.restoreDefaultKeywords(in: &settings.filter)

    let defaultKeywords = Settings.Filter.default.lyricsFilterKeys
    #expect(settings.filter.lyricsFilterKeys == defaultKeywords)
    #expect(settings.snapshot.current.filter.lyricsFilterKeys == defaultKeywords)
    #expect(keywordList.rows.map(\.keyword) == defaultKeywords)
    // The switch is not part of the reset, as in the old pane.
    #expect(settings.filter.lyricsFilterEnabled == false)
}

/// Resetting while the defaults are stored already still clears the rows the
/// user was in the middle of adding.
@Test @MainActor
func resetClearsUnsavedRowsWhenTheDefaultsAreStoredAlready() {
    var filter = Settings.Filter.default
    var keywordList = FilterKeywordList(keywords: filter.lyricsFilterKeys)
    let addedRowIdentifier = keywordList.appendBlankRow()

    keywordList.restoreDefaultKeywords(in: &filter)

    #expect(keywordList.rows.map(\.keyword) == Settings.Filter.default.lyricsFilterKeys)
    #expect(!keywordList.rows.contains { $0.id == addedRowIdentifier })
}

/// The page saves on every keystroke, and the stored keywords come back to it
/// trimmed and without blank rows. Taking them back as rows would delete the
/// row the user just added and the space just typed.
@Test
func storedKeywordsTheListWroteItselfLeaveItsRowsAlone() {
    var keywordList = FilterKeywordList(keywords: ["作词"])
    let addedRowIdentifier = keywordList.appendBlankRow()
    keywordList.rows[0].keyword = "作词 "
    let rowsBeforeFollowing = keywordList.rows

    keywordList.follow(storedKeywords: ["作词"])

    #expect(keywordList.rows == rowsBeforeFollowing)
    #expect(keywordList.rows.last?.id == addedRowIdentifier)
}

/// Keywords stored from elsewhere — a reset, another window — replace the rows.
@Test
func storedKeywordsFromElsewhereReplaceTheRows() {
    var keywordList = FilterKeywordList(keywords: ["作词"])
    _ = keywordList.appendBlankRow()

    keywordList.follow(storedKeywords: ["作曲", "编曲"])

    #expect(keywordList.rows.map(\.keyword) == ["作曲", "编曲"])
}

@Test
func everyRowHasItsOwnIdentity() {
    var keywordList = FilterKeywordList(keywords: ["作词", "作词"])
    let firstAddedRowIdentifier = keywordList.appendBlankRow()
    let secondAddedRowIdentifier = keywordList.appendBlankRow()

    #expect(Set(keywordList.rows.map(\.id)).count == 4)
    #expect(firstAddedRowIdentifier != secondAddedRowIdentifier)

    // Removing one of two equal keywords keeps the other.
    keywordList.removeRows(withIdentifiers: [keywordList.rows[0].id])
    #expect(keywordList.rows.map(\.keyword) == ["作词", "", ""])
}

@Test
func theListStoresItsKeywordsNormalized() {
    var keywordList = FilterKeywordList(keywords: [])
    _ = keywordList.appendBlankRow()
    let rowIdentifier = keywordList.appendBlankRow()
    keywordList.rows[1].keyword = " /^\\.$ "

    #expect(keywordList.keywords == ["/^\\.$"])
    #expect(keywordList.keywordsToStore(over: []) == ["/^\\.$"])
    #expect(keywordList.keywordsToStore(over: ["/^\\.$"]) == nil)
    #expect(keywordList.rows[1].id == rowIdentifier)
}

/// The old window stored keywords as typed, and a trailing space is how a user
/// kept `by ` from hiding every line with "baby" in it. The page writes what
/// its rows hold when it goes away, edited or not.
@Test
func keywordsTheUserDidNotEditStayAsStored() {
    let storedKeywords = ["by ", "作词"]
    var keywordList = FilterKeywordList(keywords: storedKeywords)
    #expect(keywordList.keywordsToStore(over: storedKeywords) == nil)

    // Editing one row leaves the others alone.
    keywordList.rows[1].keyword = "作曲 "
    #expect(keywordList.keywordsToStore(over: storedKeywords) == ["by ", "作曲"])
}

/// A stored keyword of nothing but spaces hides every line with a space in it,
/// and nobody can see it in the list.
@Test
func blankStoredKeywordsAreDropped() {
    let keywordList = FilterKeywordList(keywords: ["by ", "  ", ""])
    #expect(keywordList.keywordsToStore(over: ["by ", "  ", ""]) == ["by "])
}
