import AppKit
import LyricsXSettings
import Testing

// Changing the desktop lyrics font keeps the old font as the fallback, so
// characters the new font lacks still draw in the font the user had: the old
// pane did this in `fontChanged(from:to:sender:)`, and the Desktop Lyrics
// page keeps doing it through `DesktopLyricsFontFallbackPolicy`.

private func font(named fontName: String, size: CGFloat = 24) throws -> NSFont {
    try #require(NSFont(name: fontName, size: size), "\(fontName) is a font every Mac has")
}

@Test
func changingTheDesktopFontPushesTheOldOneToTheFallbacks() throws {
    let fallbackFontNames = DesktopLyricsFontFallbackPolicy.fallbackFontNames(
        [],
        afterChangingFrom: try font(named: "Optima-Regular"),
        to: try font(named: "Helvetica")
    )

    #expect(fallbackFontNames == ["Optima-Regular"])
}

@Test
func theOldFontGoesFirstAndTheListKeepsItsLimit() throws {
    let fallbackFontNames = DesktopLyricsFontFallbackPolicy.fallbackFontNames(
        ["Menlo-Regular"],
        afterChangingFrom: try font(named: "Optima-Regular"),
        to: try font(named: "Helvetica")
    )

    #expect(fallbackFontNames == ["Optima-Regular"])
    #expect(DesktopLyricsFontFallbackPolicy.maximumFallbackCount == 1)
}

@Test
func theNewFontLeavesTheFallbacks() throws {
    let fallbackFontNames = DesktopLyricsFontFallbackPolicy.fallbackFontNames(
        ["Helvetica"],
        afterChangingFrom: try font(named: "Optima-Regular"),
        to: try font(named: "Helvetica")
    )

    #expect(fallbackFontNames == ["Optima-Regular"])
}

@Test
func anotherFaceOfTheSameFamilyStillPushesTheOldFace() throws {
    let fallbackFontNames = DesktopLyricsFontFallbackPolicy.fallbackFontNames(
        [],
        afterChangingFrom: try font(named: "Helvetica"),
        to: try font(named: "Helvetica-Bold")
    )

    #expect(fallbackFontNames == ["Helvetica"])
}

@Test
func changingOnlyTheSizeKeepsTheFallbacks() throws {
    let fallbackFontNames = DesktopLyricsFontFallbackPolicy.fallbackFontNames(
        ["Menlo-Regular"],
        afterChangingFrom: try font(named: "Optima-Regular", size: 24),
        to: try font(named: "Optima-Regular", size: 32)
    )

    #expect(fallbackFontNames == ["Menlo-Regular"])
}
