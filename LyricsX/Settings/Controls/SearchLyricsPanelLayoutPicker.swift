import Combine
import LyricsAppCore
import LyricsFoundation
import SwiftUI

/// The menu that picks the Search Lyrics panel's layout. The panel follows a
/// change at once.
///
/// The layout stays in `UserDefaults`, where `defaults write` can set it too
/// (`SearchLyricsPanelLayoutChoice`). The label is the layout's, as a
/// `Picker`'s.
struct SearchLyricsPanelLayoutPicker<Label: View>: View {
    @State
    private var searchLyricsPanelLayout = SearchLyricsPanelLayoutChoice()

    private let label: Label

    init(@ViewBuilder label: () -> Label) {
        self.label = label()
    }

    var body: some View {
        Picker(selection: searchLyricsPanelLayoutSelection) {
            Text("Side by Side")
                .tag(LyricsSearchPanelLayout.split)
            Text("Stacked")
                .tag(LyricsSearchPanelLayout.stacked)
        } label: {
            label
        }
        .onAppear(perform: searchLyricsPanelLayout.start)
    }

    private var searchLyricsPanelLayoutSelection: Binding<LyricsSearchPanelLayout> {
        Binding {
            searchLyricsPanelLayout.layout
        } set: { layout in
            searchLyricsPanelLayout.choose(layout)
        }
    }
}

/// The Search Lyrics panel's layout as its menu edits it: read from, and
/// stored to, `UserDefaults` under `LyricsSearchPanelLayout`, where the panel
/// reads it.
///
/// From `start()` it follows the key through key-value observing, so the menu
/// shows a layout set with `defaults write` while it is open, as the old
/// pane's did.
@MainActor
@Observable
final class SearchLyricsPanelLayoutChoice {
    /// The stored layout once `start()` has read it.
    private(set) var layout = LyricsSearchPanelLayout.default

    @ObservationIgnored
    private var layoutObservation: AnyCancellable?

    /// Reads the stored layout and follows the key, once.
    func start() {
        guard layoutObservation == nil else { return }
        layout = LyricsSearchPanelLayout.resolve(from: defaults)
        layoutObservation = defaults.publisher(for: .lyricsSearchPanelLayout)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.followStoredLayout()
                }
            }
    }

    /// Stores `layout`; the panel follows at once.
    func choose(_ layout: LyricsSearchPanelLayout) {
        layout.store(in: defaults)
        self.layout = layout
    }

    private func followStoredLayout() {
        let storedLayout = LyricsSearchPanelLayout.resolve(from: defaults)
        if storedLayout != layout {
            layout = storedLayout
        }
    }
}
