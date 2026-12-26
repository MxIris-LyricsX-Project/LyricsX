import AppKit

// MARK: - Identifier

extension NSUserInterfaceItemIdentifier {
    static let searchResultColumnTitle = NSUserInterfaceItemIdentifier("SearchResult.TableColumn.Title")
    static let searchResultColumnArtist = NSUserInterfaceItemIdentifier("SearchResult.TableColumn.Artist")
    static let searchResultColumnSource = NSUserInterfaceItemIdentifier("SearchResult.TableColumn.Source")
    static let searchResultColumnQuality = NSUserInterfaceItemIdentifier("SearchResult.TableColumn.Quality")
    /// The split layout's single column: title, artist, source and score in one two-line row.
    static let searchResultColumnSummary = NSUserInterfaceItemIdentifier("SearchResult.TableColumn.Summary")
}

extension NSStoryboard.SceneIdentifier {
    static let desktopLyricsWindow = NSStoryboard.SceneIdentifier("DesktopLyricsWindow")
    static let lyricsHUDAccessory = NSStoryboard.SceneIdentifier("LyricsHUDAccessory")
}
