import LyricsXSettings
import SwiftUI
import UIFoundationSettingsUI

/// The Filter page: the lyrics filter's switch, and the keywords whose lines
/// it hides.
///
/// The keywords are a shared control (`FilterKeywordListEditor`), which
/// stores every edit as it is made and brings its own buttons.
struct FilterSettingsPage: View {
    static var settingsPage: SettingsPage {
        SettingsPage(
            String(localized: "Filter", comment: "Title of the settings page for the lyrics filter."),
            id: SettingsPageIdentifier.filter.rawValue,
            plainSymbol: "line.3.horizontal.decrease"
        ) {
            FilterSettingsPage()
        }
    }

    @Setting(\.filter.lyricsFilterEnabled)
    private var lyricsFilterEnabled

    var body: some View {
        SettingsForm {
            Section {
                Toggle(isOn: $lyricsFilterEnabled) {
                    Text("Enable lyrics filter")
                    Text("Lyrics lines matching following rules will be ignored. Use \"/\" to start a regular expression.")
                }
            }

            Section {
                FilterKeywordListEditor()
            }
        }
    }
}
