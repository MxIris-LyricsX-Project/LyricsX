import AppKit
import Combine
import LyricsAppCore
import LyricsFoundation
import SwiftUI

/// The lyrics offsets set per player and output device, shown over the
/// General page by "Per Player & Output…" beside the global offset.
///
/// The top row edits the offset of what plays now; the table lists every
/// offset set so far, including ones for devices that are not connected, and
/// edits each in place (`PlaybackRouteLyricsOffsets.changeOffset(ofEntryFor:to:)`,
/// tested in the package). Every edit is stored through
/// `PlaybackRouteLyricsOffsetController` as it is committed.
struct PlaybackRouteLyricsOffsetsSheet: View {
    @Environment(\.dismiss)
    private var dismiss

    @State
    private var model = PlaybackRouteLyricsOffsetsSheetModel()

    @State
    private var selectedRoutes = Set<PlaybackRoute>()

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Lyrics Offset per Player & Output")
                .bold()
            Text("Added to the global offset while that player plays through that output. A positive offset shows lyrics earlier; every AirPlay output counts as one.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)

            currentRouteRow
                .padding(.top, 16)

            offsetsTable
                .frame(height: 180)
                .padding(.top, 14)

            Button("Remove Selected Offsets", systemImage: "minus", action: removeSelectedOffsets)
                .labelStyle(.iconOnly)
                .help("Remove Selected Offsets")
                .disabled(selectedRoutes.isEmpty)
                .padding(.top, 6)

            HStack {
                Spacer()
                Button("Done") {
                    // Ends an edit in progress, which commits it.
                    NSApp.keyWindow?.makeFirstResponder(nil)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding(.top, 10)
        }
        .padding(20)
        .frame(width: 560)
        .onAppear(perform: model.start)
    }

    private var currentRouteRow: some View {
        HStack(spacing: 8) {
            if let currentPlayerIcon = model.currentPlayerIcon {
                Image(nsImage: currentPlayerIcon)
                    .resizable()
                    .frame(width: 20, height: 20)
            }
            Text(verbatim: model.currentRouteDescription)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text("Offset (ms):")
                .padding(.leading, 8)
            TextField(
                "Offset (ms):",
                value: Binding {
                    model.currentRouteOffset
                } set: { offset in
                    model.setCurrentRouteOffset(offset)
                },
                format: .number.grouping(.never)
            )
            .labelsHidden()
            .multilineTextAlignment(.center)
            .frame(width: 80)
            .disabled(model.currentRoute == nil)
        }
    }

    private var offsetsTable: some View {
        Table(model.rows, selection: $selectedRoutes) {
            TableColumn("Player") { row in
                Label {
                    Text(verbatim: row.playerName)
                        .lineLimit(1)
                } icon: {
                    Image(nsImage: row.playerIcon)
                        .resizable()
                        .frame(width: 16, height: 16)
                }
            }
            .width(min: 60, ideal: 220)
            TableColumn("Output") { row in
                Text(verbatim: row.entry.outputDeviceName)
                    .lineLimit(1)
            }
            .width(min: 60, ideal: 180)
            TableColumn("Offset (ms)") { row in
                TextField(
                    "Offset (ms)",
                    value: Binding {
                        row.entry.offset
                    } set: { offset in
                        model.changeOffset(ofEntryFor: row.id, to: offset)
                    },
                    format: .number.grouping(.never)
                )
                .labelsHidden()
                .textFieldStyle(.plain)
                .multilineTextAlignment(.trailing)
            }
            .width(min: 60, ideal: 90)
        }
        .alternatingRowBackgrounds()
        .onDeleteCommand(perform: removeSelectedOffsets)
    }

    private func removeSelectedOffsets() {
        model.removeOffsets(for: selectedRoutes)
        selectedRoutes = []
    }
}

/// What the offsets sheet shows of `PlaybackRouteLyricsOffsetController`:
/// the route playing now and its offset, and a row per offset set so far.
@MainActor
@Observable
final class PlaybackRouteLyricsOffsetsSheetModel {
    struct Row: Identifiable {
        let entry: PlaybackRouteLyricsOffsets.Entry

        /// The player's name as the system shows it, or the name stored with
        /// the offset when the app cannot be found.
        let playerName: String

        let playerIcon: NSImage

        var id: PlaybackRoute {
            entry.route
        }
    }

    private(set) var currentRoute: PlaybackRoute?

    private(set) var currentRouteDescription = ""

    private(set) var currentPlayerIcon: NSImage?

    private(set) var currentRouteOffset = 0

    private(set) var rows: [Row] = []

    /// Reached when it is used rather than stored when the model is made:
    /// the sheet makes a model on every update and keeps only the first.
    private var routeController: PlaybackRouteLyricsOffsetController {
        @Dependency(\.playbackRouteOffsets) var playbackRouteOffsets
        return playbackRouteOffsets
    }

    /// Names and icons found so far, so each player is looked up once.
    @ObservationIgnored
    private var applications: [String: NowPlayingApplication] = [:]

    @ObservationIgnored
    private var routeObservation: AnyCancellable?

    /// Reads the controller's routes and offsets and follows them, once.
    func start() {
        guard routeObservation == nil else { return }
        reloadContent()
        // `@Published` sends before the property changes; the hop to the
        // main queue is always asynchronous, so the controller reads its new
        // state by the time `reloadContent` runs.
        routeObservation = Publishers.CombineLatest3(
            routeController.$currentPlayerBundleIdentifier,
            routeController.$currentOutputDevice,
            routeController.$offsets
        )
        .receive(on: DispatchQueue.main)
        .sink { [weak self] _, _, _ in
            MainActor.assumeIsolated {
                self?.reloadContent()
            }
        }
    }

    /// Sets the offset of the route playing now, naming its player and
    /// output device as they are now.
    func setCurrentRouteOffset(_ offset: Int) {
        guard let route = routeController.currentRoute, let outputDevice = routeController.currentOutputDevice else { return }
        let application = resolvedApplication(for: route.playerBundleIdentifier)
        routeController.setOffset(offset, for: route, playerName: application.name, outputDeviceName: outputDevice.name)
    }

    func changeOffset(ofEntryFor route: PlaybackRoute, to offset: Int) {
        routeController.changeOffset(ofEntryFor: route, to: offset)
    }

    func removeOffsets(for routes: Set<PlaybackRoute>) {
        routeController.removeOffsets(for: routes)
    }

    private func reloadContent() {
        currentRoute = routeController.currentRoute
        if let currentPlayerBundleIdentifier = routeController.currentPlayerBundleIdentifier {
            let application = resolvedApplication(for: currentPlayerBundleIdentifier)
            currentPlayerIcon = application.icon
            if let currentOutputDevice = routeController.currentOutputDevice {
                currentRouteDescription = "\(application.name) → \(currentOutputDevice.name)"
            } else {
                currentRouteDescription = String(
                    localized: "No output device found.",
                    comment: "Shown in the sheet of lyrics offsets per player and output device when Core Audio reports no output device."
                )
            }
        } else {
            currentPlayerIcon = nil
            currentRouteDescription = String(
                localized: "No player is playing.",
                comment: "Shown in the sheet of lyrics offsets per player and output device when no player can be told."
            )
        }
        currentRouteOffset = routeController.offsets.offset(for: currentRoute)
        rows = routeController.offsets.entries.map { entry in
            let application = resolvedApplication(for: entry.route.playerBundleIdentifier)
            let isFound = application.name != entry.route.playerBundleIdentifier
            return Row(entry: entry, playerName: isFound ? application.name : entry.playerName, playerIcon: application.icon)
        }
    }

    private func resolvedApplication(for bundleIdentifier: String) -> NowPlayingApplication {
        if let application = applications[bundleIdentifier] {
            return application
        }
        let application = NowPlayingApplication(bundleIdentifier: bundleIdentifier)
        applications[bundleIdentifier] = application
        return application
    }
}
