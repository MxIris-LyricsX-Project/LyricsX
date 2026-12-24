import LyricsAppCore
import LyricsSettings
import SwiftUI
import UIFoundationSettingsUI

/// The full path of the folder lyrics are saved in, for the line under
/// `LyricsSavingLocationPicker`: LyricsX's own `~/Music/LyricsX` included,
/// which the menu shows by name only.
///
/// One selectable line, truncated in the middle when it is too long, with the
/// whole path in its tooltip. It is as wide as its text, so the layout it is
/// in decides which edge it lines up with. Which folder it is comes from
/// `LyricsSavingLocationOptions`, as the menu's selection does.
struct LyricsSavingPathText: View {
    @Setting(\.general)
    private var general

    @Dependency(\.settingsSnapshot)
    private var settingsSnapshot

    /// The saving folder's bookmark, resolved once per stored bookmark and
    /// never renewed here, for the reasons `LyricsSavingLocationPicker` gives.
    @State
    private var customSavingFolder = BookmarkResolutionCache<URL>.lyricsCustomSavingDirectory()

    var body: some View {
        let savingPath = savingPath
        Text(verbatim: savingPath)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .truncationMode(.middle)
            .textSelection(.enabled)
            .help(savingPath)
    }

    private var savingPath: String {
        LyricsSavingLocationOptions(
            storedPopUpIndex: general.lyricsSavingPathPopUpIndex,
            customFolderURL: customSavingFolder.resolution(of: general.lyricsCustomSavingPathBookmark)
        )
        .savingFolderURL(lyricsXFolderURL: settingsSnapshot.lyricsDefaultSavingDirectory)
        .path
    }
}
