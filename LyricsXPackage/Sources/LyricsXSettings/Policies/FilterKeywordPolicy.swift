import Foundation

/// What the Filter page stores of the keyword list it edits.
public enum FilterKeywordPolicy {
    /// `keywords` without surrounding whitespace and without blank rows, in
    /// the order given; duplicates stay.
    ///
    /// A plain keyword filters every line containing it, so a blank one — a
    /// row just added and not yet typed into — would filter every line.
    public static func normalized(_ keywords: [String]) -> [String] {
        keywords
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }
}
