import Foundation

/// The Filter page's keyword table while the user edits it: one row per
/// keyword, blank rows included, each with an identity of its own.
///
/// The page writes ``keywords`` after every edit, so the lyrics filter follows
/// at once, and takes the stored keywords back through
/// ``follow(storedKeywords:)`` when something else changes them.
public struct FilterKeywordList: Equatable, Sendable {
    public struct Row: Identifiable, Equatable, Sendable {
        /// Tells two rows with the same keyword apart, and keeps a row the
        /// same row while its keyword is typed.
        public let id: UUID

        /// What the row shows, as typed: a new row is blank, and surrounding
        /// spaces stay until the keyword is stored.
        public var keyword: String

        public init(keyword: String) {
            id = UUID()
            self.keyword = keyword
        }
    }

    public var rows: [Row]

    public init(keywords: [String]) {
        rows = keywords.map(Row.init(keyword:))
    }

    /// What the rows store: ``FilterKeywordPolicy/normalized(_:)``.
    public var keywords: [String] {
        FilterKeywordPolicy.normalized(rows.map(\.keyword))
    }

    /// Adds a blank row at the end, for the user to type a keyword into.
    /// It stores nothing until then.
    @discardableResult
    public mutating func appendBlankRow() -> Row.ID {
        let row = Row(keyword: "")
        rows.append(row)
        return row.id
    }

    public mutating func removeRows(withIdentifiers identifiers: Set<Row.ID>) {
        rows.removeAll { identifiers.contains($0.id) }
    }

    /// ``keywords``, when they differ from `storedKeywords`; `nil` when
    /// writing them would change nothing — after an edit to a blank row, or to
    /// a keyword's surrounding spaces.
    public func keywordsToStore(over storedKeywords: [String]) -> [String]? {
        let keywords = keywords
        return keywords == storedKeywords ? nil : keywords
    }

    /// Takes `storedKeywords` as the rows, unless they are what the rows
    /// already store.
    ///
    /// Every edit the page writes comes back here trimmed and without blank
    /// rows; replacing the rows then would delete the row the user just added,
    /// or the space just typed.
    public mutating func follow(storedKeywords: [String]) {
        guard storedKeywords != keywords else { return }
        rows = storedKeywords.map(Row.init(keyword:))
    }

    /// Reset: stores the keywords the app ships with in `filter` and shows
    /// them, dropping rows not yet stored. Leaves the filter's switch as it
    /// is, as the old pane's Reset did.
    public mutating func restoreDefaultKeywords(in filter: inout Settings.Filter) {
        let defaultKeywords = Settings.Filter.default.lyricsFilterKeys
        filter.lyricsFilterKeys = defaultKeywords
        rows = defaultKeywords.map(Row.init(keyword:))
    }
}
