import Foundation
import Testing

// How macOS treats the security-scoped bookmark that keeps a custom lyrics
// library, in a process that, like LyricsX, is not sandboxed. The app keeps
// a bookmark to the directory, resolves it whenever it saves or reads the
// library, and reads library files through it.

@Suite("Security-scoped bookmarks to a lyrics library")
struct SecurityScopedBookmarkProbes {
    private let workingDirectoryURL = FileManager.default.temporaryDirectory
        .appendingPathComponent("SecurityScopedBookmarkProbes-\(UUID().uuidString)", isDirectory: true)

    @Test("a bookmark follows a renamed library directory and says it is stale")
    func bookmarkFollowsARenamedDirectory() throws {
        defer { try? FileManager.default.removeItem(at: workingDirectoryURL) }
        let originalURL = workingDirectoryURL.appendingPathComponent("Lyrics", isDirectory: true)
        let renamedURL = workingDirectoryURL.appendingPathComponent("Renamed Lyrics", isDirectory: true)
        try FileManager.default.createDirectory(at: originalURL, withIntermediateDirectories: true)
        let bookmark = try originalURL.bookmarkData(options: [.withSecurityScope])

        try FileManager.default.moveItem(at: originalURL, to: renamedURL)
        var bookmarkDataIsStale = false
        let resolvedURL = try URL(
            resolvingBookmarkData: bookmark,
            options: [.withSecurityScope],
            bookmarkDataIsStale: &bookmarkDataIsStale
        )

        #expect(resolvedURL.resolvingSymlinksInPath().path == renamedURL.resolvingSymlinksInPath().path)
        #expect(bookmarkDataIsStale, "a bookmark resolved after the directory moved should say it is stale")
    }

    @Test("access to a library file can be started on a URL built inside the resolved directory")
    func accessStartsOnAFileURLInsideTheDirectory() throws {
        defer { try? FileManager.default.removeItem(at: workingDirectoryURL) }
        let directoryURL = workingDirectoryURL.appendingPathComponent("Lyrics", isDirectory: true)
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        try Data("[00:01.00]Line\n".utf8).write(to: directoryURL.appendingPathComponent("Title - Artist.lrcx"))
        let bookmark = try directoryURL.bookmarkData(options: [.withSecurityScope])
        var bookmarkDataIsStale = false
        let resolvedDirectoryURL = try URL(
            resolvingBookmarkData: bookmark,
            options: [.withSecurityScope],
            bookmarkDataIsStale: &bookmarkDataIsStale
        )

        let fileURL = resolvedDirectoryURL.appendingPathComponent("Title - Artist.lrcx")
        let didStartAccess = fileURL.startAccessingSecurityScopedResource()
        defer {
            if didStartAccess {
                fileURL.stopAccessingSecurityScopedResource()
            }
        }

        #expect(didStartAccess, "the lookup starts access on the file's own URL and gives up when this fails")
    }
}
