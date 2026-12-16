import Foundation
import Testing
import UIFoundationSettings
@testable import LyricsXSettings

// The folder chosen for saving lyrics is kept as a security-scoped bookmark,
// which goes stale when the folder is moved. Reading and saving lyrics renews
// it, so the folder is found again after its next move. The General page only
// shows the folder, and observes the bookmark it shows: renewing there would
// write the bookmark, run the page's body again, resolve the new bookmark and,
// while the system kept calling it stale, renew it again — a loop of writes.

@MainActor
private func makeSettings() -> SettingsAccess {
    SettingsAccess(store: SettingsStore(defaultValue: Settings(), storage: InMemorySettingsStorage(), autoSaveDelay: .seconds(60)))
}

/// A folder's security-scoped bookmark, made stale by moving the folder, and
/// where the folder is now. The caller removes `folderURL`'s parent.
private struct MovedFolder {
    let parentURL: URL
    let staleBookmark: Data
    let folderURL: URL

    init() throws {
        parentURL = FileManager.default.temporaryDirectory
            .appending(path: "LyricsCustomSavingDirectoryTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        let originalURL = parentURL.appending(path: "Lyrics", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: originalURL, withIntermediateDirectories: true)
        staleBookmark = try originalURL.bookmarkData(options: [.withSecurityScope])
        folderURL = parentURL.appending(path: "Moved Lyrics", directoryHint: .isDirectory)
        try FileManager.default.moveItem(at: originalURL, to: folderURL)
    }

    func samePath(as url: URL?) -> Bool {
        url?.resolvingSymlinksInPath().path == folderURL.resolvingSymlinksInPath().path
    }
}

/// Runs what is queued on the main queue so far, as the main thread would
/// before the next update: where a renewed bookmark is written.
@MainActor
private func runMainQueue() async {
    await withCheckedContinuation { continuation in
        DispatchQueue.main.async { continuation.resume() }
    }
}

@Test @MainActor
func readingTheSavingFolderRenewsAStaleBookmark() async throws {
    let movedFolder = try MovedFolder()
    defer { try? FileManager.default.removeItem(at: movedFolder.parentURL) }
    let settings = makeSettings()
    settings.general.lyricsCustomSavingPathBookmark = movedFolder.staleBookmark

    let directoryURL = withDependencies {
        $0.settings = settings
    } operation: {
        LyricsCustomSavingDirectory.directoryURL(resolving: movedFolder.staleBookmark)
    }
    await runMainQueue()

    #expect(movedFolder.samePath(as: directoryURL))
    let renewedBookmark = try #require(settings.general.lyricsCustomSavingPathBookmark)
    #expect(renewedBookmark != movedFolder.staleBookmark, "the stale bookmark was not renewed")
    var renewedBookmarkIsStale = false
    let renewedURL = try URL(resolvingBookmarkData: renewedBookmark, options: [.withSecurityScope], bookmarkDataIsStale: &renewedBookmarkIsStale)
    #expect(movedFolder.samePath(as: renewedURL))
    #expect(!renewedBookmarkIsStale)
}

@Test @MainActor
func showingTheSavingFolderNeverWritesItsBookmark() async throws {
    let movedFolder = try MovedFolder()
    defer { try? FileManager.default.removeItem(at: movedFolder.parentURL) }
    let settings = makeSettings()
    settings.general.lyricsCustomSavingPathBookmark = movedFolder.staleBookmark

    // What the General page keeps, and asks on each update.
    let cache = BookmarkResolutionCache<URL>.lyricsCustomSavingDirectory()
    let directoryURL = withDependencies {
        $0.settings = settings
    } operation: {
        cache.resolution(of: settings.general.lyricsCustomSavingPathBookmark)
    }
    await runMainQueue()

    #expect(movedFolder.samePath(as: directoryURL))
    #expect(settings.general.lyricsCustomSavingPathBookmark == movedFolder.staleBookmark, "showing the folder wrote a renewed bookmark")
}
