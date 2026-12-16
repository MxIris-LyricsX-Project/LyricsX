import LyricsXFoundation
import LyricsXSettings
import SwiftUI
import UIFoundationSettingsUI

/// The classic settings window's Source pane, laid out as the old window's:
/// how lyrics are ranked, what dragging does, the sources in a table with a
/// Priority column of numbers and a Source column of switches, and the
/// playing app's own service bonus with its note indented under it.
///
/// It holds what the old Source pane held; the cover art bonus and the
/// Musixmatch token, which the sidebar style's Lyrics Sources page also
/// shows, are on the classic Lab pane, where the old window had them. The
/// ranking modes and the table are the sidebar page's shared controls
/// (`LyricsSourceOrderingModePicker`, `LyricsSourceListEditor` in its classic
/// look), so both styles rank, drag and switch sources under one set of
/// rules.
struct ClassicSourceSettingsPane: View {
    static var settingsPage: SettingsPage {
        SettingsPage(
            title,
            id: ClassicSettingsPaneIdentifier.source.rawValue,
            plainSymbol: "list.bullet"
        ) {
            ClassicSourceSettingsPane()
        }
    }

    private static var title: String {
        String(localized: "Source", comment: "Title of the classic settings window's pane for the lyrics sources.")
    }

    @Setting(\.lyricsSources)
    private var lyricsSources

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            LyricsSourceOrderingModePicker()
            Text("Drag rows to reorder source priority. Scores within 0.02 of each other count as tied.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
            LyricsSourceListEditor(showsPriorityColumn: true)
                .padding(.top, 16)
            Toggle("Prefer lyrics from the playing app's own service", isOn: $lyricsSources.playerLyricsSourceBoostEnabled)
                // Ranking by source order first compares scores only between
                // lyrics of one source, and those all get the playing app's
                // bonus or none of them do, so in that mode the switch changes
                // nothing.
                .disabled(orderingMode == .sourceFirst)
                .padding(.top, 16)
            Text("While QQ Music, NetEase Cloud Music, Kugou or Music plays, lyrics from its own service score 0.1 higher.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, 16)
                .padding(.top, 4)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 24)
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private var orderingMode: LyricsSourceOrderingMode {
        LyricsSourceOrderingMode(storedRawValue: lyricsSources.lyricsSourceOrderingMode)
    }
}
