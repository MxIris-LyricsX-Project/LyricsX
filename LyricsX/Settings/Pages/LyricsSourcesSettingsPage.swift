import LyricsAppCore
import LyricsFoundation
import LyricsSettings
import SwiftUI
import UIFoundationSettingsUI

/// The Lyrics Sources page: how lyrics are ranked, the sources in priority
/// order with a switch on each, the two score bonuses, and the Musixmatch
/// token.
///
/// It holds what the old Source pane held, plus the cover art bonus and the
/// Musixmatch token from the Lab pane. The ranking modes, the source list and
/// the token field are shared controls (`LyricsSourceOrderingModePicker`,
/// `LyricsSourceListEditor`, `LyricsSourceTokenTextField`), which bring their
/// rules and storing with them.
struct LyricsSourcesSettingsPage: View {
    static var settingsPage: SettingsPage {
        SettingsPage(
            String(localized: "Lyrics Sources", comment: "Title of the settings page for the lyrics sources."),
            id: SettingsPageIdentifier.lyricsSources.rawValue,
            plainSymbol: "list.number"
        ) {
            LyricsSourcesSettingsPage()
        }
    }

    @Setting(\.lyricsSources)
    private var lyricsSources

    var body: some View {
        SettingsForm {
            Section {
                LyricsSourceOrderingModePicker()
            }

            Section {
                Text("Drag rows to reorder source priority. Scores within 0.02 of each other count as tied.")
                    .foregroundStyle(.secondary)
                LyricsSourceListEditor()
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
                LyricsSourceTokenTextField(token: .musixmatch, prompt: Text("Enter usertoken")) {
                    Text("Musixmatch Lyrics:")
                }
            }
        }
    }

    private var orderingMode: LyricsSourceOrderingMode {
        LyricsSourceOrderingMode(storedRawValue: lyricsSources.lyricsSourceOrderingMode)
    }
}
