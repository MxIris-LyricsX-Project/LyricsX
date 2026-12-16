import LyricsXSettings
import SwiftUI

/// The menu that picks the settings window's style: the sidebar or the
/// classic toolbar. Both styles' General pages show it, so the user can
/// switch either way.
///
/// It only writes the setting. `AppDelegate` follows the setting and builds
/// the window again in the new style, on the page holding the same settings.
/// The label is the menu's, as a `Picker`'s.
struct SettingsWindowStylePicker<Label: View>: View {
    @Setting(\.general.settingsWindowStyle)
    private var settingsWindowStyle

    private let label: Label

    init(@ViewBuilder label: () -> Label) {
        self.label = label()
    }

    var body: some View {
        Picker(selection: $settingsWindowStyle) {
            Text("Sidebar")
                .tag(SettingsWindowStyle.sidebar)
            Text("Toolbar")
                .tag(SettingsWindowStyle.toolbar)
        } label: {
            label
        }
    }
}
