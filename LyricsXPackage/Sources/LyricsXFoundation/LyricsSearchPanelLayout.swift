import Foundation

/// How the Search Lyrics panel lays itself out.
///
/// Selected through a hidden user-defaults key and read whenever the panel
/// window is about to be shown while hidden, so `defaults write` takes effect
/// the next time the panel opens — the same arrangement as the lyrics panel's
/// variants, kept so the two layouts can be compared side by side.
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
}
