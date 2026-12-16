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

    // The old pane's measurements, from the Filter scene of
    // the old window's storyboard at 0de42b3b. The controls keep SwiftUI's
    // sizes; the space between them is the old pane's.

    /// The switch 24 pt below the pane's top; the list, its buttons and
    /// Reset 20 pt from the sides and the bottom.
    private static let topMargin: CGFloat = 24
    private static let sideMargin: CGFloat = 20
    private static let bottomMargin: CGFloat = 20

    /// The note 8 pt under the switch, the list 16 pt under the note.
    private static let switchToNoteSpacing: CGFloat = 8
    private static let noteToListSpacing: CGFloat = 16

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
                    .padding(.top, Self.switchToNoteSpacing)
                FilterKeywordListEditor(style: .classic)
                    .padding(.top, Self.noteToListSpacing)
            }
            .padding(.top, Self.topMargin)
            .padding(.horizontal, Self.sideMargin)
            .padding(.bottom, Self.bottomMargin)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }
}
