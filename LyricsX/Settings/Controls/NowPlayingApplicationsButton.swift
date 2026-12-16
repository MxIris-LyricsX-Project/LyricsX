import LyricsXSettings
import SwiftUI
import UIFoundationSettingsUI

/// The button that opens the list of apps the system-wide now playing app may
/// be followed from; usable while that is on.
struct NowPlayingApplicationsButton: View {
    @Setting(\.lab.useSystemWideNowPlaying)
    private var useSystemWideNowPlaying

    @State
    private var isShowingNowPlayingApplications = false

    var body: some View {
        Button("Customize allows applications") {
            isShowingNowPlayingApplications = true
        }
        .disabled(!useSystemWideNowPlaying)
        .sheet(isPresented: $isShowingNowPlayingApplications) {
            NowPlayingApplicationsSheet()
        }
    }
}
