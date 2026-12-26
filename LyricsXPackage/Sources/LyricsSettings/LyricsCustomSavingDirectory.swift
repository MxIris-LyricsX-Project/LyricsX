import Dependencies
import Foundation
import OSToolbox

/// Resolves the security-scoped bookmark of the folder chosen for saving
/// lyrics.
///
/// A bookmark goes stale when the folder is moved or renamed, and still
/// resolves to where the folder went. Where lyrics are read and saved,
/// `directoryURL(resolving:)` renews it, so the folder is found again after
/// the next move; a view that only shows the folder uses
/// `displayedDirectoryURL(resolving:)`, which never writes the settings it
/// is showing.
@Loggable(subsystem: "com.JH.LyricsX.diagnostics", category: "LyricsCustomSavingDirectory")
public enum LyricsCustomSavingDirectory {
    /// Where `bookmark` resolves to; `nil` when it no longer resolves. A stale
    /// bookmark still resolves, and a renewed one is written over it on the
    /// main thread, the only place settings are written, with the
    /// dependencies of the caller. Safe on any queue.
    public static func directoryURL(resolving bookmark: Data) -> URL? {
        guard let resolution = resolve(bookmark) else {
            return nil
        }
        if resolution.isStale, let renewedBookmark = makeRenewedBookmark(for: resolution.directoryURL) {
            storeOnMainThread(renewedBookmark, replacing: bookmark)
        }
        return resolution.directoryURL
    }

    /// Where `bookmark` resolves to, for showing the folder; `nil` when it no
    /// longer resolves. A stale bookmark is not renewed: renewing writes the
    /// settings, and a view that resolves the bookmark it observes would then
    /// resolve the new one, and renew it again while the system keeps calling
    /// it stale. Safe on any queue.
    public static func displayedDirectoryURL(resolving bookmark: Data) -> URL? {
        resolve(bookmark)?.directoryURL
    }

    private static func resolve(_ bookmark: Data) -> (directoryURL: URL, isStale: Bool)? {
        var bookmarkDataIsStale = false
        do {
            let directoryURL = try URL(
                resolvingBookmarkData: bookmark,
                options: [.withSecurityScope],
                bookmarkDataIsStale: &bookmarkDataIsStale
            )
            return (directoryURL, bookmarkDataIsStale)
        } catch {
            #log(.error, "Could not resolve the custom lyrics folder's bookmark: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    /// A bookmark for where the directory is now. When that fails the stale
    /// one stays: it still resolves, whereas writing `nil` would forget the
    /// directory — which sent the library back to ~/Music/LyricsX without a
    /// word, so the lyrics already saved were never read again.
    private static func makeRenewedBookmark(for directoryURL: URL) -> Data? {
        let didStartAccess = directoryURL.startAccessingSecurityScopedResource()
        defer {
            if didStartAccess {
                directoryURL.stopAccessingSecurityScopedResource()
            }
        }
        return try? directoryURL.bookmarkData(options: [.withSecurityScope])
    }

    /// Writes `renewedBookmark` into the settings on the main thread, unless
    /// the stored bookmark is no longer `staleBookmark` by then — the user
    /// chose another folder, or an earlier read already renewed it.
    private static func storeOnMainThread(_ renewedBookmark: Data, replacing staleBookmark: Data) {
        withEscapedDependencies { dependencies in
            DispatchQueue.main.async {
                dependencies.yield {
                    MainActor.assumeIsolated {
                        @Dependency(\.settings) var settings
                        settings.replaceCustomSavingPathBookmark(staleBookmark, with: renewedBookmark)
                    }
                }
            }
        }
    }
}

extension BookmarkResolutionCache where Resolution == URL {
    /// The cache the General page shows the saving folder through. It
    /// resolves with `LyricsCustomSavingDirectory.displayedDirectoryURL(resolving:)`,
    /// so showing the folder never renews its bookmark; that happens where
    /// lyrics are read and saved.
    public static func lyricsCustomSavingDirectory() -> BookmarkResolutionCache<URL> {
        BookmarkResolutionCache(resolve: LyricsCustomSavingDirectory.displayedDirectoryURL(resolving:))
    }
}
