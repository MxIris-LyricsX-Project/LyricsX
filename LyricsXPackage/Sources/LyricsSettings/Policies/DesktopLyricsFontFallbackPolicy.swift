import AppKit

/// What changing the desktop lyrics font does to its fallback fonts
/// (`Settings.DesktopLyrics.desktopLyricsFontNameFallback`).
///
/// The font the user leaves becomes the first fallback, so characters the new
/// font lacks still draw in the font they had. Changing only the size leaves
/// the fallbacks as they are.
public enum DesktopLyricsFontFallbackPolicy {
    /// The most fallback fonts the desktop lyrics keep.
    public static let maximumFallbackCount = 1

    /// The fallback font names after the desktop lyrics font changes from
    /// `oldFont` to `newFont`: `oldFont` first, `newFont` dropped from the
    /// rest, at most `maximumFallbackCount` of them.
    public static func fallbackFontNames(
        _ fallbackFontNames: [String],
        afterChangingFrom oldFont: NSFont,
        to newFont: NSFont
    ) -> [String] {
        let changesFont = oldFont.fontName != newFont.fontName
            || (oldFont.familyName != nil && oldFont.familyName != newFont.familyName)
        guard changesFont else {
            return fallbackFontNames
        }
        var changedFallbackFontNames = fallbackFontNames.filter { $0 != newFont.fontName }
        changedFallbackFontNames.insert(oldFont.fontName, at: 0)
        return Array(changedFallbackFontNames.prefix(maximumFallbackCount))
    }
}
