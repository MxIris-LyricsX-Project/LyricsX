import Foundation

/// Remembers what one bookmark resolved to, so a view that shows it resolves
/// it again only when the stored bookmark changes.
///
/// Resolving a security-scoped bookmark is file system work, and SwiftUI asks
/// a view for its body on every update; the General page keeps one of these
/// for the folder lyrics are saved in, as the old pane resolved it once. When
/// `resolve` renews a stale bookmark, the renewed one is stored as a new
/// value, so it is resolved once more and remembered in its turn.
///
/// A resolution that fails is remembered too: the same bookmark fails the same
/// way until it changes, or until the page is made again.
@MainActor
public final class BookmarkResolutionCache<Resolution> {
    private let resolve: @MainActor (Data) -> Resolution?

    private var resolvedBookmark: Data?

    private var resolution: Resolution?

    public init(resolve: @escaping @MainActor (Data) -> Resolution?) {
        self.resolve = resolve
    }

    /// What `bookmark` resolves to, resolving it only when it differs from
    /// the bookmark asked about last; `nil` without a bookmark.
    public func resolution(of bookmark: Data?) -> Resolution? {
        guard let bookmark else {
            resolvedBookmark = nil
            resolution = nil
            return nil
        }
        if bookmark != resolvedBookmark {
            resolution = resolve(bookmark)
            resolvedBookmark = bookmark
        }
        return resolution
    }
}
