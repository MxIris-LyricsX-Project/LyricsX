import LyricsAppCore
import LyricsFoundation
import LyricsSettings
import SwiftUI
import UIFoundationSettingsUI

/// The lyrics sources in priority order, each with a switch that turns it on
/// or off; rows can be dragged to reorder them in a ranking mode that uses the
/// order. In the sidebar style's form each row starts with its number; in the
/// classic style the list is the old Source pane's table, a header over a
/// Priority column of numbers and a Source column of switches.
///
/// The list is rebuilt from the stored order and switches on every change
/// (`LyricsSourceList`, tested in the package), so a change made elsewhere
/// shows at once. A switch turned on or off rebuilds the lyrics manager
/// through `LyricsProviderCoordinator`'s subscription to `lyricsSourceSwitchChanges`.
/// Both looks show the one list, so they drag and switch alike: rows can be
/// dragged only where `LyricsSourceList.canReorder(in:)` allows it, where the
/// numbers are dimmed otherwise, and the switches work in every mode.
///
/// It is a `List` of its own, inside the form rather than rows of it, the way
/// the Filter keywords are: `onMove` is the `List`'s drag-to-reorder.
struct LyricsSourceListEditor: View {
    /// Each source row's height in the sidebar style. The list is sized to
    /// show every row, since a nested scroll view inside the scrolling form is
    /// easy to miss; it still scrolls should a row come out taller.
    private static let sourceRowHeight: CGFloat = 32

    /// The old Source pane's table: 24 pt rows under a 28 pt header, 216 pt
    /// tall in all, with a 50 pt Priority column.
    private static let classicRowHeight: CGFloat = 24
    private static let classicHeaderHeight: CGFloat = 28
    private static let classicTableHeight: CGFloat = 216
    private static let priorityColumnWidth: CGFloat = 50
    /// The gap between the classic table's two columns, and each row's inset
    /// from the table's edges, which the header shares so its titles sit over
    /// their columns.
    private static let classicColumnSpacing: CGFloat = 8
    private static let classicRowInset: CGFloat = 8

    private let showsPriorityColumn: Bool

    @Setting(\.lyricsSources)
    private var lyricsSources

    /// - Parameter showsPriorityColumn: Whether to lay the list out as the
    ///   classic style's table, with a header and the numbers in a column of
    ///   their own.
    init(showsPriorityColumn: Bool = false) {
        self.showsPriorityColumn = showsPriorityColumn
    }

    var body: some View {
        if showsPriorityColumn {
            VStack(spacing: 0) {
                classicHeader
                sourceTable
                    // Shares its top border with the header's bottom one.
                    .padding(.top, -1)
            }
            .frame(height: Self.classicTableHeight)
        } else {
            sourceTable
        }
    }

    /// The rows, in either look.
    private var sourceTable: some View {
        let sourceList = sourceList
        let canReorder = LyricsSourceList.canReorder(in: orderingMode)
        return List {
            ForEach(Array(sourceList.sources.enumerated()), id: \.element) { index, source in
                HStack(spacing: showsPriorityColumn ? Self.classicColumnSpacing : nil) {
                    priorityNumber(index + 1, isDimmed: !canReorder)
                    Toggle(source.displayName, isOn: sourceSwitch(for: source))
                        .toggleStyle(.checkbox)
                        .help("Search for lyrics from this source")
                }
                .listRowInsets(showsPriorityColumn ? Self.classicRowInsets : nil)
            }
            .onMove(perform: canReorder ? moveSources : nil)
        }
        .listStyle(.bordered)
        .alternatingRowBackgrounds()
        .environment(\.defaultMinListRowHeight, showsPriorityColumn ? Self.classicRowHeight : Self.sourceRowHeight)
        .frame(height: showsPriorityColumn ? nil : CGFloat(sourceList.sources.count) * Self.sourceRowHeight + 4)
    }

    private static var classicRowInsets: EdgeInsets {
        EdgeInsets(top: 0, leading: classicRowInset, bottom: 0, trailing: classicRowInset)
    }

    /// A row's priority number; dimmed in a mode that ignores the order. The
    /// classic table centres it in the Priority column, as the old one did.
    @ViewBuilder
    private func priorityNumber(_ number: Int, isDimmed: Bool) -> some View {
        let text = Text(number, format: .number)
            .monospacedDigit()
            .foregroundStyle(isDimmed ? HierarchicalShapeStyle.tertiary : HierarchicalShapeStyle.primary)
        if showsPriorityColumn {
            text.frame(width: Self.priorityColumnWidth, alignment: .center)
        } else {
            text.frame(minWidth: 20, alignment: .trailing)
        }
    }

    /// The classic table's header: the two column titles, a line between
    /// them, over the rows' columns.
    private var classicHeader: some View {
        HStack(spacing: 0) {
            Text("Priority")
                .padding(.leading, 4)
                .frame(width: Self.priorityColumnWidth + Self.classicColumnSpacing / 2, alignment: .leading)
            Divider()
                .padding(.vertical, 6)
            // The classic Source pane's own key, as its title: the old
            // window's wording, not the search panel's "Source".
            Text(String(localized: "classicSettings.lyricsSource", defaultValue: "Source", comment: "Classic settings window: title of the pane for the lyrics sources and header of its table's column of sources, in the old window's wording (the search panel's \"Source\" column has a key of its own)."))
                .padding(.leading, Self.classicColumnSpacing / 2 - 1)
            Spacer(minLength: 0)
        }
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .padding(.horizontal, Self.classicRowInset)
        .frame(height: Self.classicHeaderHeight)
        .background(.background)
        .overlay {
            Rectangle()
                .strokeBorder(Color(nsColor: .separatorColor))
        }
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
