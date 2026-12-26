import AppKit
import FoundationToolbox
import LyricsSettings
import LyricsUtilities
import MediaRemoteAdapter
import SwiftUI
import UniformTypeIdentifiers

/// The apps the system-wide now playing player follows, shown over the Lab
/// page by "Customize allows applications": add apps from disk, add the app
/// playing now, remove the selected ones.
///
/// Every change is stored at once (`NowPlayingApplicationListPolicy`, tested
/// in the package), and `SelectedPlayer` follows it through the settings
/// snapshot; the old sheet stored the list only when "Close" was clicked.
@Loggable(subsystem: "com.JH.LyricsX.diagnostics", category: "NowPlayingApplicationsSheet")
struct NowPlayingApplicationsSheet: View {
    @Setting(\.lab.systemWideNowPlayingAppList)
    private var storedList

    @Environment(\.dismiss)
    private var dismiss

    @State
    private var model = NowPlayingApplicationsSheetModel()

    @State
    private var selectedBundleIdentifiers = Set<String>()

    @State
    private var isChoosingApplications = false

    var body: some View {
        let bundleIdentifiers = NowPlayingApplicationListPolicy.applications(in: storedList)
        VStack(alignment: .leading, spacing: 10) {
            Text("Now Playing Applications")
                .font(.title2)

            List(selection: $selectedBundleIdentifiers) {
                ForEach(bundleIdentifiers, id: \.self) { bundleIdentifier in
                    let application = model.application(for: bundleIdentifier)
                    Label {
                        Text(verbatim: application.name)
                    } icon: {
                        Image(nsImage: application.icon)
                            .resizable()
                            .frame(width: 20, height: 20)
                    }
                    // The identifier MediaRemote reports, which can differ
                    // from the app's own, is what the player filters on.
                    .help(Text(verbatim: bundleIdentifier))
                }
            }
            .listStyle(.bordered)
            .alternatingRowBackgrounds()
            .onDeleteCommand(perform: removeSelectedApplications)

            HStack {
                Button("Add Application", systemImage: "plus") {
                    isChoosingApplications = true
                }
                .help("Add Application")
                Button("Remove Selected Applications", systemImage: "minus", action: removeSelectedApplications)
                    .help("Remove Selected Applications")
                    .disabled(selectedBundleIdentifiers.isEmpty)
                Button("Add Current Playing") {
                    model.findCurrentPlayingApplication { bundleIdentifier in
                        add([bundleIdentifier])
                    }
                }
                .disabled(model.isFindingCurrentPlayingApplication)
                Spacer()
                Button("Close") {
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
            .labelStyle(.iconOnly)
        }
        .padding(20)
        .frame(width: 600, height: 500)
        .fileImporter(
            isPresented: $isChoosingApplications,
            allowedContentTypes: [.application],
            allowsMultipleSelection: true
        ) { result in
            switch result {
            case .success(let applicationURLs):
                let applications = applicationURLs.compactMap(NowPlayingApplication.init(url:))
                applications.forEach(model.remember)
                add(applications.map(\.bundleIdentifier))
            case .failure(let error):
                #log(.error, "The panel for choosing now playing applications failed. (\(error, privacy: .public))")
            }
        }
        .alert("No active NowPlaying source", isPresented: $model.isShowingNoCurrentPlayingApplication) {
        } message: {
            Text("Start playback in the app you want to add, then try again.")
        }
    }

    private func add(_ bundleIdentifiers: [String]) {
        if let list = NowPlayingApplicationListPolicy.list(adding: bundleIdentifiers, to: storedList) {
            storedList = list
        }
    }

    private func removeSelectedApplications() {
        if let list = NowPlayingApplicationListPolicy.list(removing: selectedBundleIdentifiers, from: storedList) {
            storedList = list
        }
        selectedBundleIdentifiers = []
    }
}

/// The now playing applications sheet's names and icons, and its probe for
/// the app playing now.
@MainActor
@Observable
final class NowPlayingApplicationsSheetModel {
    private(set) var isFindingCurrentPlayingApplication = false

    var isShowingNoCurrentPlayingApplication = false

    /// Names and icons found so far, so the list looks each app up once.
    @ObservationIgnored
    private var applications: [String: NowPlayingApplication] = [:]

    // Captures the bundle identifier MediaRemote actually reports for the
    // current NowPlaying client. Required for sources whose MediaRemote-side
    // identity diverges from the on-disk `.app`'s bundle identifier — most
    // notably iOS-on-Mac / iOS-embedded subprocesses, which report
    // `<iOS-bid>.<TeamID>` (e.g. `com.tencent.QQMusic.D5Q73692VW` from
    // QQMusic's embedded iOS process) while the open panel only sees the
    // wrapper macOS app's bundle id (`com.tencent.QQMusicMac`). The probe
    // uses a one-shot MediaController with no `--id` filter so it observes
    // every client, regardless of the host LyricsX whitelist.
    @ObservationIgnored
    private var currentPlayingProbe: MediaController?

    func application(for bundleIdentifier: String) -> NowPlayingApplication {
        if let application = applications[bundleIdentifier] {
            return application
        }
        let application = NowPlayingApplication(bundleIdentifier: bundleIdentifier)
        applications[bundleIdentifier] = application
        return application
    }

    /// Keeps the name and icon of an app chosen on disk, which Launch
    /// Services may not know by its bundle identifier.
    func remember(_ application: NowPlayingApplication) {
        applications[application.bundleIdentifier] = application
    }

    /// Asks MediaRemote which app plays now, and hands its identifier to
    /// `found`; says so when no app plays.
    func findCurrentPlayingApplication(found: @escaping (String) -> Void) {
        guard !isFindingCurrentPlayingApplication else { return }
        isFindingCurrentPlayingApplication = true
        let probe = MediaController(bundleIdentifiers: [])
        currentPlayingProbe = probe
        var didFinish = false
        probe.onTrackInfoReceived = { [weak self] trackInformation, _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard !didFinish else { return }
                    didFinish = true
                    guard let self else { return }
                    self.isFindingCurrentPlayingApplication = false
                    self.currentPlayingProbe = nil
                    if let bundleIdentifier = trackInformation?.bundleIdentifier, !bundleIdentifier.isEmpty {
                        found(bundleIdentifier)
                    } else {
                        self.isShowingNoCurrentPlayingApplication = true
                    }
                }
            }
        }
        probe.updatePlayerState()
    }
}
