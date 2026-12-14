import Foundation
import Testing
import UIFoundationSettings
@testable import LyricsXSettings

// A custom lyrics folder's bookmark goes stale when the folder moves. Readers
// off the main thread renew it for their own read and hand the renewed
// bookmark to the main thread, which writes it only over the stale bookmark it
// was made from: by then the user may have chosen another folder, or another
// read may have renewed it already. `replaceCustomSavingPathBookmark` is main
// actor isolated, so the compiler keeps the write itself on the main thread.

@MainActor
private func makeSettings() -> SettingsAccess {
    SettingsAccess(store: SettingsStore(defaultValue: Settings(), storage: InMemorySettingsStorage(), autoSaveDelay: .seconds(60)))
}

private let staleBookmark = Data([0x01, 0x02, 0x03])
private let renewedBookmark = Data([0x04, 0x05, 0x06])

@Test @MainActor
func aRenewedBookmarkReplacesTheStaleOneItWasMadeFrom() {
    let settings = makeSettings()
    settings.general.lyricsCustomSavingPathBookmark = staleBookmark

    let replaced = settings.replaceCustomSavingPathBookmark(staleBookmark, with: renewedBookmark)

    #expect(replaced)
    #expect(settings.general.lyricsCustomSavingPathBookmark == renewedBookmark)
    #expect(settings.snapshot.current.general.lyricsCustomSavingPathBookmark == renewedBookmark)
}

@Test @MainActor
func aRenewedBookmarkLeavesAFolderChosenSinceAlone() {
    let settings = makeSettings()
    let chosenBookmark = Data([0x07, 0x08])
    settings.general.lyricsCustomSavingPathBookmark = chosenBookmark

    let replaced = settings.replaceCustomSavingPathBookmark(staleBookmark, with: renewedBookmark)

    #expect(!replaced)
    #expect(settings.general.lyricsCustomSavingPathBookmark == chosenBookmark)
}

@Test @MainActor
func aRenewedBookmarkLeavesAClearedFolderAlone() {
    let settings = makeSettings()
    settings.general.lyricsCustomSavingPathBookmark = nil

    let replaced = settings.replaceCustomSavingPathBookmark(staleBookmark, with: renewedBookmark)

    #expect(!replaced)
    #expect(settings.general.lyricsCustomSavingPathBookmark == nil)
}
