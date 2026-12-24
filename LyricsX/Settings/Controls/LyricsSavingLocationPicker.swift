import AppKit
import FoundationToolbox
import LyricsAppCore
import LyricsSettings
import LyricsUtilities
import SwiftUI
import UIFoundationSettingsUI
import UniformTypeIdentifiers

/// Where lyrics are saved: the menu of folders, the folder panel behind
/// "Other…", and a button that shows the folder in Finder. The folder's full
/// path is a control of its own, `LyricsSavingPathText`, which each layout
/// puts under this one.
///
/// "Other…" stores the folder only once its panel returns one
/// (`LyricsSavingLocationOptions`, tested in `LyricsSettingsTests`); until
/// then the menu stays on where lyrics are saved. The row's label is the
/// layout's.
@Loggable(subsystem: "com.JH.LyricsX.diagnostics", category: "LyricsSavingLocationPicker")
struct LyricsSavingLocationPicker: View {
    @Setting(\.general)
    private var general

    @Dependency(\.settingsSnapshot)
    private var settingsSnapshot

    @State
    private var isChoosingSavingFolder = false

    /// The saving folder's bookmark, resolved once per stored bookmark: the
    /// body asks for it on every update. It never renews a stale bookmark:
    /// the control observes the bookmark, so renewing it here would write it,
    /// run the body again and resolve the new one. Reading and saving lyrics
    /// renews it.
    @State
    private var customSavingFolder = BookmarkResolutionCache<URL>.lyricsCustomSavingDirectory()

    var body: some View {
        let savingLocationOptions = savingLocationOptions
        HStack {
            Picker("Lyrics saving path:", selection: savingLocationSelection(savingLocationOptions)) {
                ForEach(savingLocationOptions.options, id: \.self) { option in
                    switch option {
                    case .lyricsXFolder:
                        Text("LyricsX (Default)")
                            .tag(option)
                    case .userFolder(let folderURL):
                        Text(verbatim: folderURL.lastPathComponent)
                            .help(folderURL.path)
                            .tag(option)
                    case .otherFolder:
                        Divider()
                        Text("Other...")
                            .tag(option)
                    }
                }
            }
            .labelsHidden()
            .fixedSize()
            Button("Show in Finder", systemImage: "folder") {
                NSWorkspace.shared.open(settingsSnapshot.lyricsSavingPath().0)
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .help("Show in Finder")
        }
        .fileImporter(isPresented: $isChoosingSavingFolder, allowedContentTypes: [.folder]) { result in
            switch result {
            case .success(let folderURL):
                chooseSavingFolder(folderURL)
            case .failure(let error):
                #log(.error, "The folder panel for saving lyrics failed. (\(error, privacy: .public))")
            }
        }
    }

    /// The menu as the stored index and bookmark make it. Reading the
    /// bookmark through `general` lets the menu follow a folder chosen here,
    /// and a stale bookmark once reading or saving lyrics renews it.
    private var savingLocationOptions: LyricsSavingLocationOptions {
        LyricsSavingLocationOptions(
            storedPopUpIndex: general.lyricsSavingPathPopUpIndex,
            customFolderURL: customSavingFolder.resolution(of: general.lyricsCustomSavingPathBookmark)
        )
    }

    /// Choosing "Other…" opens the folder panel and stores nothing yet, so the
    /// menu stays on where lyrics are saved until a folder comes back.
    private func savingLocationSelection(
        _ savingLocationOptions: LyricsSavingLocationOptions
    ) -> Binding<LyricsSavingLocationOptions.Option> {
        Binding {
            savingLocationOptions.selectedOption
        } set: { option in
            if let storedPopUpIndex = LyricsSavingLocationOptions.storedPopUpIndex(for: option) {
                general.lyricsSavingPathPopUpIndex = storedPopUpIndex
            } else {
                isChoosingSavingFolder = true
            }
        }
    }

    private func chooseSavingFolder(_ folderURL: URL) {
        let isAccessingFolder = folderURL.startAccessingSecurityScopedResource()
        defer {
            if isAccessingFolder {
                folderURL.stopAccessingSecurityScopedResource()
            }
        }
        var editedGeneral = general
        do {
            try LyricsSavingLocationOptions.chooseOtherFolder(folderURL, in: &editedGeneral)
            general = editedGeneral
        } catch {
            #log(.error, "Could not make a bookmark of the folder chosen for saving lyrics. (\(error, privacy: .public))")
        }
    }
}
