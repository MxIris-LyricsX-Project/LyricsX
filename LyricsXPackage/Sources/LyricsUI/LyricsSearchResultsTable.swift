import AppKit

/// The results table of the Search Lyrics panel's stacked layout: an `.inset`
/// table with title, artist, source and score columns.
///
/// Every column starts at its minimum width. An inset table whose columns are
/// wider than the clip view it is first laid out in takes itself for one that
/// scrolls sideways: column autoresizing leaves the columns as they are, the
/// last one runs on under the scroller, and every row is drawn edge to edge,
/// the selected one square instead of rounded, until the window has once been
/// widened past the columns. At their minimums the four columns fit the
/// narrowest panel's table (356 points, 339 with a scroller always shown), so
/// the table fits from the start, and autoresizing shares out the rest of its
/// width among them, the source and score columns only up to their maximums.
@MainActor
public enum LyricsSearchResultsTable {
    public enum Column: CaseIterable, Sendable {
        case title
        case artist
        case source
        case score

        public var minimumWidth: CGFloat {
            switch self {
            case .title: 60
            case .artist: 50
            case .source: 70
            // Wide enough for "1.24 +0.25".
            case .score: 90
            }
        }

        /// Nil where the column takes any width the table gives it.
        public var maximumWidth: CGFloat? {
            switch self {
            case .title, .artist: nil
            // The longest name, Apple Music, after its dot.
            case .source: 100
            case .score: 96
            }
        }

        public var alignment: NSTextAlignment {
            self == .score ? .right : .natural
        }
    }

    /// Styles `tableView` and adds a column for each case of `Column`, named
    /// and titled as the caller says.
    public static func configure(
        _ tableView: NSTableView,
        identifier: (Column) -> NSUserInterfaceItemIdentifier,
        title: (Column) -> String
    ) {
        tableView.style = .inset
        tableView.usesAlternatingRowBackgroundColors = true
        tableView.rowSizeStyle = .custom
        tableView.rowHeight = 24
        tableView.intercellSpacing = NSSize(width: 6, height: 2)
        // Every column gives way as the window narrows, and widens with it.
        tableView.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        for column in Column.allCases {
            let tableColumn = NSTableColumn(identifier: identifier(column))
            tableColumn.title = title(column)
            tableColumn.headerCell.alignment = column.alignment
            tableColumn.minWidth = column.minimumWidth
            if let maximumWidth = column.maximumWidth {
                tableColumn.maxWidth = maximumWidth
            }
            tableColumn.width = column.minimumWidth
            tableColumn.isEditable = false
            tableView.addTableColumn(tableColumn)
        }
    }
}
