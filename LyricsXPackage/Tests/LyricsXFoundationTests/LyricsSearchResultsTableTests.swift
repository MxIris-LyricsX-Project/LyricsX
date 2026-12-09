import AppKit
import Testing
@testable import LyricsXFoundation

// The stacked Search Lyrics panel's results table. Its columns first started
// at 150, 110, 100 and 96 points, together wider than the table at the panel's
// default size, so AppKit took it for a table that scrolls sideways: the score
// column ran on under the scroller, and the selected row lost its inset and
// rounded corners until the window was once widened past the columns.
// Headless: the table is laid out in a scroll view without a window.

/// The table's scroll view at the panel's narrowest (600-point window), its
/// default (720) and a wide one.
private let scrollViewWidths: [CGFloat] = [356, 476, 900]
private let scrollerStyles: [NSScroller.Style] = [.overlay, .legacy]

@MainActor
private final class ResultRows: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    /// More than the table's height shows, so a legacy scroller takes its room.
    func numberOfRows(in tableView: NSTableView) -> Int { 40 }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        NSTableCellView()
    }
}

/// Builds the table the way the panel does: its scroll view still without a
/// size when the columns go in, then laid out at `width`.
@MainActor
private func makeResultsTable(width: CGFloat, scrollerStyle: NSScroller.Style) -> (scrollView: NSScrollView, tableView: NSTableView, rows: ResultRows) {
    let rows = ResultRows()
    let scrollView = NSScrollView()
    let tableView = NSTableView()
    scrollView.documentView = tableView
    scrollView.hasVerticalScroller = true
    scrollView.autohidesScrollers = true
    scrollView.drawsBackground = false
    scrollView.scrollerStyle = scrollerStyle
    tableView.backgroundColor = .clear
    tableView.gridStyleMask = []
    LyricsSearchResultsTable.configure(
        tableView,
        identifier: { NSUserInterfaceItemIdentifier("\($0)") },
        title: { "\($0)" }
    )
    tableView.dataSource = rows
    tableView.delegate = rows
    resize(scrollView, to: width)
    return (scrollView, tableView, rows)
}

@MainActor
private func resize(_ scrollView: NSScrollView, to width: CGFloat) {
    scrollView.frame = NSRect(x: 0, y: 0, width: width, height: 290)
    scrollView.layoutSubtreeIfNeeded()
    scrollView.tile()
}

/// Whether the selected first row's selection stops short of the row's
/// leading edge, as an inset table's rounded selection does; an edge-to-edge
/// selection is square.
@MainActor
private func selectionIsInset(in tableView: NSTableView) -> Bool {
    tableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
    guard let rowView = tableView.rowView(atRow: 0, makeIfNecessary: true),
          let bitmap = rowView.bitmapImageRepForCachingDisplay(in: rowView.bounds) else {
        Issue.record("the first row has no row view to draw")
        return false
    }
    rowView.cacheDisplay(in: rowView.bounds, to: bitmap)
    let scale = CGFloat(bitmap.pixelsWide) / rowView.bounds.width
    func alpha(atX x: CGFloat) -> CGFloat {
        bitmap.colorAt(x: Int(x * scale), y: Int(rowView.bounds.midY * scale))?.alphaComponent ?? 0
    }
    // Drawn at all, or the check below proves nothing.
    guard alpha(atX: rowView.bounds.midX) > 0.5 else {
        Issue.record("the selected row draws no selection")
        return false
    }
    return alpha(atX: 2) < 0.5
}

@MainActor
@Test(arguments: scrollViewWidths, scrollerStyles)
func theTableFitsTheWidthItIsFirstLaidOutAt(width: CGFloat, scrollerStyle: NSScroller.Style) {
    let (scrollView, tableView, rows) = makeResultsTable(width: width, scrollerStyle: scrollerStyle)
    // The table holds its data source weakly.
    withExtendedLifetime(rows) {
        #expect(tableView.frame.width <= scrollView.contentView.bounds.width, "the columns run on past the table's visible width")
        #expect(selectionIsInset(in: tableView), "the selected row is drawn edge to edge, without rounded corners")
    }
}

@MainActor
@Test(arguments: scrollerStyles)
func theTableKeepsFittingAsThePanelNarrowsAndWidens(scrollerStyle: NSScroller.Style) {
    let (scrollView, tableView, rows) = makeResultsTable(width: 476, scrollerStyle: scrollerStyle)
    withExtendedLifetime(rows) {
        for width in [900, 356, 640] as [CGFloat] {
            resize(scrollView, to: width)
            #expect(tableView.frame.width <= scrollView.contentView.bounds.width, "at a \(width)-point scroll view")
        }
    }
}
