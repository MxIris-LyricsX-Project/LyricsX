import LyricsXFoundation
import LyricsXSettings
import SwiftUI
import UIFoundationSettingsUI

/// The lyrics sources in priority order, each with a switch that turns it on
/// or off; rows can be dragged to reorder them in a ranking mode that uses the
/// order.
///
/// The list is rebuilt from the stored order and switches on every change
/// (`LyricsSourceList`, tested in the package), so a change made elsewhere
/// shows at once. A switch turned on or off rebuilds the lyrics manager
/// through `AppController`'s subscription to `lyricsSourceSwitchChanges`.
///
/// It is a `List` of its own, inside the form rather than rows of it, the way
/// the Filter keywords are: `onMove` is the `List`'s drag-to-reorder.
struct LyricsSourceListEditor: View {
    /// Each source row's height. The list is sized to show every row, since
    /// a nested scroll view inside the scrolling form is easy to miss; it
    /// still scrolls should a row come out taller.
    private static let sourceRowHeight: CGFloat = 32

    @Setting(\.lyricsSources)
    private var lyricsSources

    var body: some View {
        let sourceList = sourceList
        let canReorder = LyricsSourceList.canReorder(in: orderingMode)
        List {
            ForEach(Array(sourceList.sources.enumerated()), id: \.element) { index, source in
                HStack {
                    // The priority number; dimmed in a mode that ignores it.
                    Text(index + 1, format: .number)
                        .monospacedDigit()
                        .foregroundStyle(canReorder ? HierarchicalShapeStyle.primary : HierarchicalShapeStyle.tertiary)
                        .frame(minWidth: 20, alignment: .trailing)
                    Toggle(source.displayName, isOn: sourceSwitch(for: source))
                        .toggleStyle(.checkbox)
                        .help("Search for lyrics from this source")
                }
            }
            .onMove(perform: canReorder ? moveSources : nil)
        }
        .listStyle(.bordered)
        .alternatingRowBackgrounds()
        .environment(\.defaultMinListRowHeight, Self.sourceRowHeight)
        .frame(height: CGFloat(sourceList.sources.count) * Self.sourceRowHeight + 4)
    }

    private var orderingMode: LyricsSourceOrderingMode {
        LyricsSourceOrderingMode(storedRawValue: lyricsSources.lyricsSourceOrderingMode)
    }

    /// The stored order and switches, read afresh, so a change made elsewhere
    /// shows at once.
    private var sourceList: LyricsSourceList {
        LyricsSourceList(
            storedPriorityOrder: lyricsSources.lyricsSourcePriorityOrder,
            disabledSourceIdentifiers: lyricsSources.disabledLyricsSources
        )
    }

    private func sourceSwitch(for source: LyricsProviders.ServiceID) -> Binding<Bool> {
        Binding {
            sourceList.isEnabled(source)
        } set: { isEnabled in
            var editedSourceList = sourceList
            editedSourceList.setEnabled(isEnabled, for: source)
            lyricsSources.disabledLyricsSources = editedSourceList.disabledSourceIdentifiers
        }
    }

    private func moveSources(fromOffsets offsets: IndexSet, toOffset destination: Int) {
        var editedSourceList = sourceList
        if editedSourceList.moveSources(fromOffsets: offsets, toOffset: destination, in: orderingMode) {
            lyricsSources.lyricsSourcePriorityOrder = editedSourceList.storedPriorityOrder
        }
    }
}
