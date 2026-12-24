import Foundation

/// The General page's "Save lyrics in" menu, worked out from the stored
/// `Settings.General.lyricsSavingPathPopUpIndex` and the folder the user chose.
///
/// The stored value is the old pop-up's index: 0 for LyricsX's folder, any
/// other index for the chosen folder (the old pop-up could leave 2 or 3).
/// `LyricsSavingLocation(popUpIndex:)` in `LyricsPolicies` reads it the
/// same way when saving; the settings module does not depend on that module,
/// and `theSelectedOptionIsWhereLyricsAreSaved` keeps the two the same.
public struct LyricsSavingLocationOptions: Equatable, Sendable {
    public enum Option: Hashable, Sendable {
        /// LyricsX's own folder, `~/Music/LyricsX`.
        case lyricsXFolder
        /// The folder the user chose, where its bookmark resolves to.
        case userFolder(URL)
        /// Opens a folder panel; the page stores what it returns.
        case otherFolder
    }

    /// The rows in menu order. The user folder is there only while its
    /// bookmark resolves to a folder.
    public let options: [Option]

    /// Where lyrics are saved: the chosen folder when the index says so and
    /// the folder is there, LyricsX's folder otherwise.
    public let selectedOption: Option

    /// - Parameter customFolderURL: the folder the stored bookmark resolves
    ///   to, `nil` without a bookmark or when it no longer resolves.
    public init(storedPopUpIndex: Int, customFolderURL: URL?) {
        if let customFolderURL {
            options = [.lyricsXFolder, .userFolder(customFolderURL), .otherFolder]
            selectedOption = storedPopUpIndex == Self.lyricsXFolderPopUpIndex
                ? .lyricsXFolder
                : .userFolder(customFolderURL)
        } else {
            options = [.lyricsXFolder, .otherFolder]
            selectedOption = .lyricsXFolder
        }
    }

    /// The folder `selectedOption` saves lyrics in, whose path the settings
    /// window writes out under the menu.
    ///
    /// - Parameter lyricsXFolderURL: LyricsX's own folder, `~/Music/LyricsX`.
    public func savingFolderURL(lyricsXFolderURL: URL) -> URL {
        switch selectedOption {
        case .userFolder(let folderURL):
            return folderURL
        case .lyricsXFolder, .otherFolder:
            // "Other…" is never selected: it stores nothing until its panel
            // returns a folder.
            return lyricsXFolderURL
        }
    }

    /// What choosing `option` stores in `lyricsSavingPathPopUpIndex`; `nil` for
    /// `otherFolder`, which stores nothing until its panel returns a folder —
    /// the page then stores the folder's bookmark and `userFolder`'s index.
    public static func storedPopUpIndex(for option: Option) -> Int? {
        switch option {
        case .lyricsXFolder:
            return lyricsXFolderPopUpIndex
        case .userFolder:
            return userFolderPopUpIndex
        case .otherFolder:
            return nil
        }
    }

    private static let lyricsXFolderPopUpIndex = 0
    private static let userFolderPopUpIndex = 1
}

extension LyricsSavingLocationOptions {
    /// Saves lyrics in `folderURL` from now on — the folder "Other…"'s panel
    /// returned: stores a security-scoped bookmark of it, which is how the app
    /// reaches the folder again after a relaunch, and selects it.
    ///
    /// - Throws: the error making the bookmark threw; the settings are then
    ///   left as they were, where the old pane selected the folder and stored
    ///   no bookmark for it.
    public static func chooseOtherFolder(_ folderURL: URL, in general: inout Settings.General) throws {
        let bookmark = try folderURL.bookmarkData(options: [.withSecurityScope])
        general.lyricsCustomSavingPathBookmark = bookmark
        general.lyricsSavingPathPopUpIndex = userFolderPopUpIndex
    }
}
