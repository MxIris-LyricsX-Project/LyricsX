import AppKit
import FoundationToolbox
import LaunchAtLogin
import LyricsXSettings
import MusicPlayer
import SwiftUI
import UIFoundationSettingsUI
import UniformTypeIdentifiers

/// The General page: the preferred player, where lyrics are saved and read
/// from, how they are searched and shown, the global offset, and the app's
/// language, login and update options.
///
/// It holds what the old General pane held. The rules behind its controls
/// are in `LyricsXSettings` and tested there: choosing a player clears what
/// it turns off (`preferredPlayerChoice`, through `PreferredPlayerPolicy`),
/// "Other…" stores the folder only once its panel returns one
/// (`LyricsSavingLocationOptions`), and the language menu writes
/// `AppleLanguages` (`InterfaceLanguagePolicy`). The helper login item
/// follows the launch-and-quit setting through `AppDelegate`'s subscription,
/// not through this page.
@Loggable(subsystem: "com.JH.LyricsX.diagnostics", category: "GeneralSettingsPage")
struct GeneralSettingsPage: View {
    static var settingsPage: SettingsPage {
        SettingsPage(
            String(localized: "General", comment: "Title of the settings page for general settings."),
            id: SettingsPageIdentifier.general.rawValue,
            symbol: "gearshape"
        ) {
            GeneralSettingsPage()
        }
    }

    /// The languages the language menu offers, after Automatic.
    private static let interfaceLanguageIdentifiers = InterfaceLanguagePolicy.languageIdentifiers(
        fromLocalizations: Bundle.main.localizations
    )

    @Setting(\.general)
    private var general

    @Dependency(\.settingsSnapshot)
    private var settingsSnapshot

    /// The language menu's selection; `nil` is Automatic. It lives in
    /// `UserDefaults` beside `AppleLanguages`, which nothing observes, so the
    /// page keeps its own copy and writes each change.
    @State
    private var interfaceLanguageIdentifier = InterfaceLanguagePolicy.selectedLanguageIdentifier(
        storedSelectedLanguage: defaults[.selectedLanguage],
        among: Self.interfaceLanguageIdentifiers
    )

    @State
    private var isChoosingSavingFolder = false

    /// The saving folder's bookmark, resolved once per stored bookmark: the
    /// body asks for it on every update. It never renews a stale bookmark:
    /// the page observes the bookmark, so renewing it here would write it, run
    /// the body again and resolve the new one. Reading and saving lyrics
    /// renews it.
    @State
    private var customSavingFolder = BookmarkResolutionCache<URL>.lyricsCustomSavingDirectory()

    @State
    private var globalLyricsOffset = GlobalLyricsOffsetField()

    @FocusState
    private var globalLyricsOffsetFieldIsFocused: Bool

    @State
    private var isShowingPlaybackRouteLyricsOffsets = false

    var body: some View {
        let playerAdjustments = PreferredPlayerPolicy.adjustments(forPlayerIndex: general.preferredPlayerIndex)
        SettingsForm {
            Section("Preferred music player") {
                Picker(selection: $general.preferredPlayerChoice) {
                    playerLabel(Text("Auto"), icon: #imageLiteral(resourceName: "now_playing_icon"))
                        .tag(PreferredPlayerPolicy.automaticPlayerIndex)
                    ForEach(Self.playerIndices, id: \.self) { playerIndex in
                        if let player = MusicPlayerName(index: playerIndex) {
                            playerLabel(Text(verbatim: Self.title(of: player)), icon: player.icon)
                                .tag(playerIndex)
                        }
                    }
                } label: {
                    EmptyView()
                }
                .pickerStyle(.radioGroup)
                .labelsHidden()
                Toggle("Auto launch & quit with music player", isOn: $general.launchAndQuitWithPlayer)
                    .disabled(playerAdjustments.disablesLaunchAndQuitWithPlayer)
            }

            Section("Lyrics Files") {
                savingLocationRow
                Toggle(isOn: $general.ignoreCachedLyricsLibrary) {
                    Text("Always ignore saved lyrics and search again")
                    Text("Skips only lyrics LyricsX saved itself, not embedded, beside-track or hand-picked ones. Used anyway when a search finds nothing.")
                }
                Toggle("Load lyrics from music file (order: embedded > beside)", isOn: $general.loadLyricsBesideTrack)
                    .disabled(playerAdjustments.disablesLyricsBesideTrack)
                Toggle("Allow writing changes back to lyrics beside the track", isOn: $general.writeBackToLyricsBesideTrack)
                    .disabled(playerAdjustments.disablesLyricsBesideTrack || !general.loadLyricsBesideTrack)
            }

            Section("Search & Display") {
                Toggle(isOn: $general.strictSearchEnabled) {
                    Text("Strict Search")
                    Text("Search result match the exact search term")
                }
                Toggle(isOn: $general.stripSearchTitleBracketsEnabled) {
                    Text("Strip brackets from search title")
                    Text("Strip brackets from the title before searching. Strict Search then matches the stripped title.")
                }
                Toggle("Prefer bilingual lyrics", isOn: $general.preferBilingualLyrics)
                Picker("Auto Chinese conversion:", selection: $general.chineseConversionIndex) {
                    Text("No Conversion").tag(0)
                    Text("Simplified Chinese").tag(1)
                    Text("Traditional Chinese").tag(2)
                    Text("Traditional Chinese(Taiwan)").tag(3)
                    Text("Traditional Chinese(Hong Kong)").tag(4)
                }
                LabeledContent("Global offset (ms):") {
                    HStack {
                        TextField("Global offset (ms):", text: $globalLyricsOffset.text)
                            .labelsHidden()
                            .multilineTextAlignment(.center)
                            .frame(width: 100)
                            .focused($globalLyricsOffsetFieldIsFocused)
                            .onSubmit { globalLyricsOffset.store() }
                        Button("Per Player & Output…") {
                            isShowingPlaybackRouteLyricsOffsets = true
                        }
                    }
                }
            }

            Section("App") {
                Picker("Language (Requires Restart):", selection: $interfaceLanguageIdentifier) {
                    Text("Auto").tag(String?.none)
                    Divider()
                    ForEach(Self.interfaceLanguageIdentifiers, id: \.self) { languageIdentifier in
                        Text(verbatim: InterfaceLanguagePolicy.displayName(for: languageIdentifier))
                            .tag(String?.some(languageIdentifier))
                    }
                }
                LaunchAtLogin.Toggle {
                    Text("Launch at login")
                }
                Toggle("Hide Menu Bar Items", isOn: $general.hideMenuBarItems)
                Toggle("Receive beta updates", isOn: $general.receiveBetaUpdates)
            }
        }
        .onChange(of: interfaceLanguageIdentifier) { _, languageIdentifier in
            storeInterfaceLanguage(languageIdentifier)
        }
        .onAppear { globalLyricsOffset.load() }
        // The offset is stored when editing ends, as the old field stored it:
        // on Return, and when the field loses focus, the page goes away or
        // the window closes.
        .onChange(of: globalLyricsOffsetFieldIsFocused) { _, isFocused in
            if !isFocused {
                globalLyricsOffset.store()
            }
        }
        .onDisappear(perform: storePendingEdits)
        .onSettingsWindowClose(perform: storePendingEdits)
        .sheet(isPresented: $isShowingPlaybackRouteLyricsOffsets) {
            PlaybackRouteLyricsOffsetsSheet()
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

    // MARK: - Preferred player

    /// The players in `MusicPlayerName(index:)` order, after Automatic.
    private static let playerIndices = Array(0 ... 4)

    /// The names the old pane showed: Music is still "iTunes" there, and
    /// none of them is translated.
    private static func title(of player: MusicPlayerName) -> String {
        switch player {
        case .appleMusic: "iTunes"
        case .spotify: "Spotify"
        case .vox: "Vox"
        case .audirvana: "Audirvana"
        case .swinsian: "Swinsian"
        }
    }

    private func playerLabel(_ title: Text, icon: NSImage) -> some View {
        Label {
            title
        } icon: {
            Image(nsImage: icon)
                .resizable()
                .scaledToFit()
                .frame(width: 18, height: 18)
        }
    }

    // MARK: - Saving location

    private var savingLocationRow: some View {
        let savingLocationOptions = savingLocationOptions
        return LabeledContent("Lyrics saving path:") {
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
        }
    }

    /// The menu as the stored index and bookmark make it. Reading the
    /// bookmark through `general` lets the page follow a folder chosen here,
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

    // MARK: - Global offset

    private func storePendingEdits() {
        globalLyricsOffset.store()
    }

    // MARK: - Language

    private func storeInterfaceLanguage(_ languageIdentifier: String?) {
        let storedLanguages = InterfaceLanguagePolicy.storedLanguages(forLanguageIdentifier: languageIdentifier)
        if let selectedLanguage = storedLanguages.selectedLanguage {
            defaults[.selectedLanguage] = selectedLanguage
        } else {
            defaults.remove(.selectedLanguage)
        }
        if let appleLanguages = storedLanguages.appleLanguages {
            defaults[.appleLanguages] = appleLanguages
        } else {
            defaults.remove(.appleLanguages)
        }
    }
}

/// The global lyrics offset as the General page edits it: the text in the
/// field, stored when editing ends.
@MainActor
@Observable
final class GlobalLyricsOffsetField {
    var text = ""

    /// What the settings hold, as far as this field knows; `nil` until
    /// `load()`.
    @ObservationIgnored
    private var storedOffset: Int?

    /// Reads the stored offset into the field, once.
    func load() {
        guard storedOffset == nil else { return }
        @Dependency(\.settings) var settings
        let offset = settings.general.globalLyricsOffset
        storedOffset = offset
        text = String(offset)
    }

    /// Stores the text when it is a whole number of milliseconds that differs
    /// from what is stored. Any other text goes back to the stored offset,
    /// which is what the old field's number formatter kept.
    func store() {
        guard let storedOffset else { return }
        guard let offset = Int(text.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            text = String(storedOffset)
            return
        }
        text = String(offset)
        guard offset != storedOffset else { return }
        @Dependency(\.settings) var settings
        settings.general.globalLyricsOffset = offset
        self.storedOffset = offset
    }
}
