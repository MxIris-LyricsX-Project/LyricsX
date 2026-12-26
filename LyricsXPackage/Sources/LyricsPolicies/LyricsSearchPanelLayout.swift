import Foundation

/// How the Search Lyrics panel lays itself out.
///
/// Picked on the Lab settings page, or with `defaults write` under `userDefaultsKey`;
/// the panel follows a change at once, so the two layouts can be compared
/// side by side.
public enum LyricsSearchPanelLayout: String, CaseIterable, Sendable {
    /// The results in the window's sidebar under the two search fields, the
    /// selected result's cover, names and preview beside them, and Apply in
    /// the toolbar.
    case split
    /// The panel's original arrangement restyled: the search fields in the
    /// toolbar, the results table above the preview, Apply at the bottom.
    case stacked

    public static let userDefaultsKey = "LyricsSearchPanelLayout"
    public static let `default`: LyricsSearchPanelLayout = .split

    public static func resolve(from userDefaults: UserDefaults) -> LyricsSearchPanelLayout {
        guard let rawValue = userDefaults.string(forKey: userDefaultsKey),
              let layout = LyricsSearchPanelLayout(rawValue: rawValue) else {
            return .default
        }
        return layout
    }

    /// Makes this the layout `resolve(from:)` reads back.
    public func store(in userDefaults: UserDefaults) {
        userDefaults.set(rawValue, forKey: Self.userDefaultsKey)
    }
}
