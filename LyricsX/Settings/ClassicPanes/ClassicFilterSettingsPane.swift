import LyricsXSettings
import SwiftUI
import UIFoundationSettingsUI

/// The classic settings window's Filter pane, laid out as the old window's:
/// the lyrics filter's switch and what it does, then the keywords in a list
/// without a header, with small + and − buttons under it and Reset at the
/// bottom right.
///
/// It edits the keywords the sidebar style's Filter page edits, through the
/// same shared control (`FilterKeywordListEditor`) in its classic look: every
/// edit is stored as it is made under `FilterKeywordList`'s rules, and + adds
/// a blank row to type into, in both styles.
struct ClassicFilterSettingsPane: View {
    static var settingsPage: SettingsPage {
        SettingsPage(
            title,
            id: ClassicSettingsPaneIdentifier.filter.rawValue,
            plainSymbol: "line.3.horizontal.decrease"
        ) {
            ClassicFilterSettingsPane()
        }
    }

    private static var title: String {
        String(localized: "Filter", comment: "Title of the settings page for the lyrics filter.")
    }

    @Setting(\.filter.lyricsFilterEnabled)
    private var lyricsFilterEnabled

    var body: some View {
        ClassicSettingsPaneScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Toggle("Enable lyrics filter", isOn: $lyricsFilterEnabled)
                Text("Lyrics lines matching following rules will be ignored. Use \"/\" to start a regular expression.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)
                FilterKeywordListEditor(style: .classic)
                    .padding(.top, 16)
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }
}
