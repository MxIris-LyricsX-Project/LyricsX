import LyricsAppCore
import LyricsFoundation
import LyricsSettings
import SwiftUI
import UIFoundationSettingsUI

/// How lyrics are ranked, as three radio buttons.
///
/// Choosing a mode also keeps the superseded `LyricsSourcePriorityEnabled`
/// checkbox in step, so a downgraded build that still reads it lands on the
/// nearest equivalent (`LyricsSourceOrderingMode.legacySourcePriorityEnabled`,
/// tested in `LyricsSourceListTests`). The buttons carry their own titles; the
/// group has no label.
struct LyricsSourceOrderingModePicker: View {
    @Setting(\.lyricsSources)
    private var lyricsSources

    var body: some View {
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

    private var orderingMode: LyricsSourceOrderingMode {
        LyricsSourceOrderingMode(storedRawValue: lyricsSources.lyricsSourceOrderingMode)
    }

    private var orderingModeSelection: Binding<LyricsSourceOrderingMode> {
        Binding {
            orderingMode
        } set: { mode in
            lyricsSources.lyricsSourceOrderingMode = mode.rawValue
            defaults[.lyricsSourcePriorityEnabled] = mode.legacySourcePriorityEnabled
        }
    }
}
