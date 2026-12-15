import LyricsXFoundation
import LyricsXSettings
import SwiftUI
import UIFoundationSettingsUI

/// The Lyrics Sources page: how lyrics are ranked, the sources in priority
/// order with a switch on each, the two score bonuses, and the Musixmatch
/// token.
///
/// It holds what the old Source pane held, plus the cover art bonus and the
/// Musixmatch token from the Lab pane. The list is rebuilt from the stored
/// order and switches on every change (`LyricsSourceList`): rows can be
/// dragged only in a ranking mode that uses the order, and a switch turned on
/// or off rebuilds the lyrics manager through `AppController`'s subscription
/// to `lyricsSourceSwitchChanges`. Both are tested in the package.
///
/// The list is a `List` of its own inside the form rather than rows of the
/// form, the way the Filter page lists its keywords: `onMove` is the
/// `List`'s drag-to-reorder.
struct LyricsSourcesSettingsPage: View {
    static var settingsPage: SettingsPage {
        SettingsPage(
            String(localized: "Lyrics Sources", comment: "Title of the settings page for the lyrics sources."),
            id: SettingsPageIdentifier.lyricsSources.rawValue,
            symbol: "list.number"
        ) {
            LyricsSourcesSettingsPage()
        }
    }

    /// Each source row's height. The list is sized to show every row, since
    /// a nested scroll view inside the scrolling form is easy to miss; it
    /// still scrolls should a row come out taller.
    private static let sourceRowHeight: CGFloat = 32

    @Setting(\.lyricsSources)
    private var lyricsSources

    @State
    private var musixmatchToken = LyricsSourceTokenField(token: .musixmatch)

    @FocusState
    private var musixmatchTokenFieldIsFocused: Bool

    var body: some View {
        SettingsForm {
            Section {
                Picker(selection: orderingModeSelection) {
                    Text("Rank by match score only")
                        .tag(LyricsSourceOrderingMode.qualityOnly)
                    Text("Rank by source order first")
                        .tag(LyricsSourceOrderingMode.sourceFirst)
                    Text("Rank by match score, break ties by source order")
                        .tag(LyricsSourceOrderingMode.qualityFirstSourceTieBreak)
                } label: {
                    EmptyView()
                }
                .pickerStyle(.radioGroup)
                .labelsHidden()
            }

            Section {
                Text("Drag rows to reorder source priority. Scores within 0.02 of each other count as tied.")
                    .foregroundStyle(.secondary)
                sourceTable
            }

            Section {
                Toggle(isOn: $lyricsSources.playerLyricsSourceBoostEnabled) {
                    Text("Prefer lyrics from the playing app's own service")
                    Text("While QQ Music, NetEase Cloud Music, Kugou or Music plays, lyrics from its own service score 0.1 higher.")
                }
                // Ranking by source order first compares scores only between
                // lyrics of one source, and those all get the playing app's
                // bonus or none of them do, so in that mode the switch changes
                // nothing.
                .disabled(orderingMode == .sourceFirst)
                Toggle(
                    "Boost lyrics whose cover art matches the playing track",
                    isOn: $lyricsSources.artworkSimilarityBoostEnabled
                )
            }

            Section {
                SecureField("Musixmatch Lyrics:", text: $musixmatchToken.text, prompt: Text("Enter usertoken"))
                    .focused($musixmatchTokenFieldIsFocused)
                    .onSubmit { musixmatchToken.store() }
            }
        }
        .onAppear { musixmatchToken.load() }
        // The old field stored the token when editing ended: on Return, and
        // when the field lost focus or the pane or its window went away.
        .onChange(of: musixmatchTokenFieldIsFocused) { _, isFocused in
            if !isFocused {
                musixmatchToken.store()
            }
        }
        .onDisappear(perform: storePendingEdits)
        .onSettingsWindowClose(perform: storePendingEdits)
    }

    private func storePendingEdits() {
        musixmatchToken.store()
    }

    private var sourceTable: some View {
        let sourceList = sourceList
        let canReorder = LyricsSourceList.canReorder(in: orderingMode)
        return List {
            ForEach(Array(sourceList.sources.enumerated()), id: \.element) { index, source in
                HStack {
                    // The priority number; dimmed in a mode that ignores it.
                    Text(index + 1, format: .number)
                        .monospacedDigit()
                        .foregroundStyle(canReorder ? HierarchicalShapeStyle.primary : HierarchicalShapeStyle.tertiary)
                        .frame(minWidth: 20, alignment: .trailing)
                    Toggle(source.displayName, isOn: sourceSwitch(for: source))
                        .toggleStyle(.checkbox)
                        .help("Search for lyrics from this source")
                }
            }
            .onMove(perform: canReorder ? moveSources : nil)
        }
        .listStyle(.bordered)
        .alternatingRowBackgrounds()
        .environment(\.defaultMinListRowHeight, Self.sourceRowHeight)
        .frame(height: CGFloat(sourceList.sources.count) * Self.sourceRowHeight + 4)
    }

    private var orderingMode: LyricsSourceOrderingMode {
        LyricsSourceOrderingMode(storedRawValue: lyricsSources.lyricsSourceOrderingMode)
    }

    /// Also keeps the superseded `LyricsSourcePriorityEnabled` checkbox in
    /// step, so a downgraded build that still reads it lands on the nearest
    /// equivalent.
    private var orderingModeSelection: Binding<LyricsSourceOrderingMode> {
        Binding {
            orderingMode
        } set: { mode in
            lyricsSources.lyricsSourceOrderingMode = mode.rawValue
            defaults[.lyricsSourcePriorityEnabled] = mode.legacySourcePriorityEnabled
        }
    }

    /// The stored order and switches, read afresh, so a change made elsewhere
    /// shows at once.
    private var sourceList: LyricsSourceList {
        LyricsSourceList(
            storedPriorityOrder: lyricsSources.lyricsSourcePriorityOrder,
            disabledSourceIdentifiers: lyricsSources.disabledLyricsSources
        )
    }

    private func sourceSwitch(for source: LyricsProviders.ServiceID) -> Binding<Bool> {
        Binding {
            sourceList.isEnabled(source)
        } set: { isEnabled in
            var editedSourceList = sourceList
            editedSourceList.setEnabled(isEnabled, for: source)
            lyricsSources.disabledLyricsSources = editedSourceList.disabledSourceIdentifiers
        }
    }

    private func moveSources(fromOffsets offsets: IndexSet, toOffset destination: Int) {
        var editedSourceList = sourceList
        if editedSourceList.moveSources(fromOffsets: offsets, toOffset: destination, in: orderingMode) {
            lyricsSources.lyricsSourcePriorityOrder = editedSourceList.storedPriorityOrder
        }
    }
}

/// A lyrics source token as a settings page edits it: the text in the field,
/// read from the Keychain when the page appears and stored there when editing
/// ends.
///
/// Storing a changed token rebuilds the lyrics manager, which creates the
/// sources with the tokens it reads.
@MainActor
@Observable
final class LyricsSourceTokenField {
    let token: LyricsSourceToken

    var text = ""

    /// What the Keychain holds, as far as this field knows; `nil` until
    /// `load()`.
    @ObservationIgnored
    private var storedText: String?

    init(token: LyricsSourceToken) {
        self.token = token
    }

    /// Reads the token into the field, once.
    func load() {
        guard storedText == nil else { return }
        let storedText = LyricsSourceTokenStore.token(token) ?? ""
        self.storedText = storedText
        text = storedText
    }

    /// Stores the text, trimmed, when it differs from what is stored; an empty
    /// field removes the token. Nothing before `load()`.
    func store() {
        guard let storedText else { return }
        let trimmedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmedText != storedText else { return }
        LyricsSourceTokenStore.store(trimmedText, for: token)
        self.storedText = trimmedText
        Task { @MainActor in await AppController.shared.updateLyricsManager() }
    }
}
