import Foundation
import LyricsXSettings
import Testing

// The General page works its saving menu out on every update, and the saving
// folder comes from a security-scoped bookmark. `BookmarkResolutionCache`
// resolves a bookmark once and again only when the stored bookmark changes —
// a renewed bookmark included. Resolving is a parameter here: no file system.

/// Counts the bookmarks it resolves, and answers from `folders`.
@MainActor
private final class Resolver {
    let folders: [Data: URL]
    private(set) var resolvedBookmarks: [Data] = []

    init(folders: [Data: URL]) {
        self.folders = folders
    }

    func resolve(_ bookmark: Data) -> URL? {
        resolvedBookmarks.append(bookmark)
        return folders[bookmark]
    }
}

private let chosenBookmark = Data([0x01])
private let renewedBookmark = Data([0x02])
private let chosenFolder = URL(filePath: "/Users/someone/Lyrics", directoryHint: .isDirectory)
private let movedFolder = URL(filePath: "/Users/someone/Moved Lyrics", directoryHint: .isDirectory)

@Test @MainActor
func aBookmarkIsResolvedOnceHoweverOftenThePageAsks() {
    let resolver = Resolver(folders: [chosenBookmark: chosenFolder])
    let cache = BookmarkResolutionCache(resolve: resolver.resolve)

    let resolutions = (0 ..< 5).map { _ in cache.resolution(of: chosenBookmark) }

    #expect(resolutions == Array(repeating: chosenFolder, count: 5))
    #expect(resolver.resolvedBookmarks == [chosenBookmark])
}

@Test @MainActor
func aChangedBookmarkIsResolvedAgain() {
    let resolver = Resolver(folders: [chosenBookmark: chosenFolder, renewedBookmark: movedFolder])
    let cache = BookmarkResolutionCache(resolve: resolver.resolve)

    #expect(cache.resolution(of: chosenBookmark) == chosenFolder)
    // The stale bookmark was renewed, and the renewed one stored.
    #expect(cache.resolution(of: renewedBookmark) == movedFolder)
    #expect(cache.resolution(of: renewedBookmark) == movedFolder)

    #expect(resolver.resolvedBookmarks == [chosenBookmark, renewedBookmark])
}

@Test @MainActor
func noBookmarkResolvesToNothingWithoutResolving() {
    let resolver = Resolver(folders: [chosenBookmark: chosenFolder])
    let cache = BookmarkResolutionCache(resolve: resolver.resolve)

    #expect(cache.resolution(of: chosenBookmark) == chosenFolder)
    #expect(cache.resolution(of: nil) == nil)
    // Choosing the same folder again after clearing it resolves it again.
    #expect(cache.resolution(of: chosenBookmark) == chosenFolder)

    #expect(resolver.resolvedBookmarks == [chosenBookmark, chosenBookmark])
}

@Test @MainActor
func aBookmarkThatDoesNotResolveIsNotTriedOnEveryUpdate() {
    let resolver = Resolver(folders: [:])
    let cache = BookmarkResolutionCache(resolve: resolver.resolve)

    #expect(cache.resolution(of: chosenBookmark) == nil)
    #expect(cache.resolution(of: chosenBookmark) == nil)

    #expect(resolver.resolvedBookmarks == [chosenBookmark])
}
