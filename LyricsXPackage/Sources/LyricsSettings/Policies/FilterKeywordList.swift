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

        /// The keyword the row was made from; `nil` for a row the user added.
        private let storedKeyword: String?

        /// A row the user adds.
        public init(keyword: String) {
            id = UUID()
            self.keyword = keyword
            storedKeyword = nil
        }

        fileprivate init(storedKeyword: String) {
            id = UUID()
            keyword = storedKeyword
            self.storedKeyword = storedKeyword
        }

        /// What the row stores, or `nil` for nothing.
        fileprivate var keywordToStore: String? {
            // The old window stored keywords as typed, and a trailing space
            // keeps `by ` from hiding every line with "baby" in it. A blank one
            // goes all the same: it hides every line with a space.
            guard let normalizedKeyword = FilterKeywordPolicy.normalized([keyword]).first else { return nil }
            return keyword == storedKeyword ? keyword : normalizedKeyword
        }
    }

    public var rows: [Row]

    public init(keywords: [String]) {
        rows = keywords.map(Row.init(storedKeyword:))
    }

    /// What the rows store: the ones the user edited or added by
    /// ``FilterKeywordPolicy/normalized(_:)``, the others as they were stored.
    public var keywords: [String] {
        rows.compactMap(\.keywordToStore)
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
        rows = storedKeywords.map(Row.init(storedKeyword:))
    }

    /// Reset: stores the keywords the app ships with in `filter` and shows
    /// them, dropping rows not yet stored. Leaves the filter's switch as it
    /// is, as the old pane's Reset did.
    public mutating func restoreDefaultKeywords(in filter: inout Settings.Filter) {
        let defaultKeywords = Settings.Filter.default.lyricsFilterKeys
        filter.lyricsFilterKeys = defaultKeywords
        rows = defaultKeywords.map(Row.init(storedKeyword:))
    }
}
