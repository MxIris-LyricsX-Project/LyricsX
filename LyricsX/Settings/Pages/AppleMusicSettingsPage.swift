import LyricsAppCore
import LyricsSettings
import SwiftUI
import UIFoundationSettingsUI

/// The Apple Music page: recovering original names through MusicKit, and the
/// `media-user-token` that turns on Apple Music lyrics, with the region and
/// lyrics language they are asked in.
///
/// It holds what the old Lab pane's "Apple Music" box held, as shared
/// controls: the name recovery switch and the two override fields
/// (`AppleMusicSettingsControls`), and the token field
/// (`LyricsSourceTokenTextField`), which stores the token in the Keychain as
/// the Musixmatch token on the Lyrics Sources page is stored; each stored
/// change rebuilds the lyrics sources, which checks the token again. The row
/// under the token says what `LyricsProviderCoordinator`'s token check found
/// (`AppleMusicTokenStatus`, tested in the package), through the page's
/// `AppleMusicSettingsPageModel`.
struct AppleMusicSettingsPage: View {
    static var settingsPage: SettingsPage {
        SettingsPage(
            String(localized: "Apple Music", comment: "Title of the settings page for Apple Music lyrics and name recovery."),
            id: SettingsPageIdentifier.appleMusic.rawValue,
            plainSymbol: "music.note"
        ) {
            AppleMusicSettingsPage()
        }
    }

    @State
    private var model = AppleMusicSettingsPageModel()

    var body: some View {
        SettingsForm {
            Section {
                AppleMusicSettingsControls.NameRecoveryToggle {
                    Text("Recover original song and artist names via MusicKit (Apple Music only)")
                }
            }

            Section {
                LyricsSourceTokenTextField(
                    token: .appleMusicMediaUser,
                    prompt: Text("Paste media-user-token from music.apple.com")
                ) {
                    Text("User Token:")
                }
                AppleMusicTokenStatusView(status: model.tokenStatus, checkAgain: model.checkTokenAgain)
                AppleMusicSettingsControls.OverrideTextField(\.appleMusicStorefront, prompt: Text("Auto-detect (e.g. cn, us, jp)")) {
                    Text("Storefront:")
                }
                AppleMusicSettingsControls.OverrideTextField(\.appleMusicLanguage, prompt: Text("System default (e.g. zh-Hans, ja-JP)")) {
                    Text("Lyrics Language:")
                }
            }
        }
        .onAppear {
            model.start()
            // A token can expire while the app runs; what the row says should
            // be what Apple Music says now, not what it said at launch.
            model.checkTokenAgainIfOneIsStored()
        }
        // The page stays in the window while it is closed, so it does not
        // appear again when the window comes back; it checks then too, as the
        // old pane did on every appearance.
        .onSettingsWindowReopen(perform: model.checkTokenAgainIfOneIsStored)
    }
}
