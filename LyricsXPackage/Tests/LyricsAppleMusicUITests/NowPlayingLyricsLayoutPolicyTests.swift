import CoreGraphics
import Testing
@testable import LyricsAppleMusicUI

/// Music's Now Playing sizing on macOS 27.2.1, as the function at
/// `0x1010342e0` computes it. The font stops at 50 pt there: the 72 pt step
/// Music 26.6 took from 760 pt up is gone. The expected values are the literals
/// read out of the binary, plus the 2026-09-05 view-hierarchy capture as a
/// worked example (a 533.5 pt lyrics column → 38 pt).
struct NowPlayingLyricsLayoutPolicyTests {
    @Test(arguments: [
        (lyricsWidth: CGFloat(0), expectedFontSize: CGFloat(24)),
        (lyricsWidth: 299.9, expectedFontSize: 24),
        (lyricsWidth: 300, expectedFontSize: 28),
        (lyricsWidth: 527.9, expectedFontSize: 28),
        (lyricsWidth: 528, expectedFontSize: 38),
        (lyricsWidth: 533.5, expectedFontSize: 38),
        (lyricsWidth: 671.9, expectedFontSize: 38),
        (lyricsWidth: 672, expectedFontSize: 50),
        (lyricsWidth: 759.9, expectedFontSize: 50),
        (lyricsWidth: 760, expectedFontSize: 50),
        (lyricsWidth: 1200, expectedFontSize: 50),
    ])
    func mainFontSizeStepsByTheLyricsViewWidth(lyricsWidth: CGFloat, expectedFontSize: CGFloat) {
        #expect(
            AppleMusicLyrics.NowPlayingLyricsLayoutPolicy.mainFontSize(forLyricsWidth: lyricsWidth)
                == expectedFontSize
        )
    }

    /// Music's lyrics view is a fixed share of its window, and the panel hands
    /// its own lyrics column a larger one, so stepping by the panel's column
    /// would run a size (or two) hot. The expected values are what Music
    /// renders in a window of that width: 38 pt in the 1176 pt captured window,
    /// 28 pt in the 993 pt side-by-side screenshot, 50 pt full screen on every
    /// display.
    @Test(arguments: [
        (panelWidth: CGFloat(1176), lyricsColumnWidth: CGFloat(646.8), expectedFontSize: CGFloat(38)),
        (panelWidth: 993, lyricsColumnWidth: 546.1, expectedFontSize: 28),
        (panelWidth: 1512, lyricsColumnWidth: 831.6, expectedFontSize: 50),
        (panelWidth: 1728, lyricsColumnWidth: 950.4, expectedFontSize: 50),
        (panelWidth: 2560, lyricsColumnWidth: 1408, expectedFontSize: 50),
        (panelWidth: 640, lyricsColumnWidth: 592, expectedFontSize: 24),
    ])
    func mainFontSizeMatchesMusicInAWindowOfTheSameWidth(
        panelWidth: CGFloat,
        lyricsColumnWidth: CGFloat,
        expectedFontSize: CGFloat
    ) {
        #expect(
            AppleMusicLyrics.NowPlayingLyricsLayoutPolicy.mainFontSize(
                forPanelWidth: panelWidth,
                lyricsColumnWidth: lyricsColumnWidth
            ) == expectedFontSize
        )
    }

    @Test func aColumnNarrowerThanMusicsShareGovernsTheFontItself() {
        #expect(
            AppleMusicLyrics.NowPlayingLyricsLayoutPolicy.mainFontSize(
                forPanelWidth: 1176,
                lyricsColumnWidth: 320
            ) == 28
        )
    }

    @Test func translationFontIsMusicsLargeTranslationScale() {
        let translationFontSize = AppleMusicLyrics.NowPlayingLyricsLayoutPolicy.translationFontSize(forMainFontSize: 38)
        #expect(abs(translationFontSize - 21.66) < 0.000_001)
    }

    /// Music lays its Now Playing lines 50 pt apart whatever the font size.
    @MainActor
    @Test(arguments: [CGFloat(24), 28, 38, 50])
    func linesSitMusicsFiftyPointsApartAtEveryFontStep(mainFontSize: CGFloat) {
        let rowView = AppleMusicLyrics.SyncedLyricsLineView()
        rowView.updateFonts(
            mainFontSize: mainFontSize,
            translationFontSize: AppleMusicLyrics.NowPlayingLyricsLayoutPolicy.translationFontSize(forMainFontSize: mainFontSize)
        )
        // Two rows' paddings meet between their lines.
        #expect(rowView.verticalPadding * 2 == 50)
    }

    @Test func followingFadesOverOneHundredTwentyEightPointsAndScrollingOverThirty() {
        #expect(AppleMusicLyrics.NowPlayingLyricsLayoutPolicy.edgeFadeDistance(isFollowing: true) == 128)
        #expect(AppleMusicLyrics.NowPlayingLyricsLayoutPolicy.edgeFadeDistance(isFollowing: false) == 30)
    }

    @Test func fadeLocationsMirrorMusicsMaskAtBothEdges() {
        let locations = AppleMusicLyrics.NowPlayingLyricsLayoutPolicy.edgeFadeLocations(
            viewportHeight: 800,
            fadeDistance: 128
        )
        #expect(locations.count == 4)
        #expect(locations[0] == 0)
        #expect(abs(locations[1] - 0.16) < 0.000_001)
        #expect(abs(locations[2] - 0.84) < 0.000_001)
        #expect(locations[3] == 1)
    }

    @Test(arguments: [CGFloat(200), 0])
    func fadesMeetInTheMiddleInsteadOfCrossingWhenTheViewportIsShort(viewportHeight: CGFloat) {
        let locations = AppleMusicLyrics.NowPlayingLyricsLayoutPolicy.edgeFadeLocations(
            viewportHeight: viewportHeight,
            fadeDistance: 128
        )
        #expect(locations == [0, 0.5, 0.5, 1])
    }

    @Test func contentCentreAnchorPutsTheLinesCentreOnTheAnchor() {
        // The capture: artwork centre 361.5 pt down, first line 40 pt tall.
        let topInset = AppleMusicLyrics.LineTransitionPlan.selectedLineTopInset(
            anchor: .contentCenter(y: 361.5),
            visibleHeight: 723,
            contentCenterOffset: 20,
            firstBaselineOffset: 55
        )
        #expect(abs(topInset - 341.5) < 0.000_001)
    }

    @Test func contentCentreAnchorNeverStartsTheDocumentAboveItsTop() {
        let topInset = AppleMusicLyrics.LineTransitionPlan.selectedLineTopInset(
            anchor: .contentCenter(y: 10),
            visibleHeight: 723,
            contentCenterOffset: 45,
            firstBaselineOffset: 55
        )
        #expect(topInset == 0)
    }

    @Test func baselineFractionAnchorKeepsTheLegacyFortyPercentRule() {
        let topInset = AppleMusicLyrics.LineTransitionPlan.selectedLineTopInset(
            anchor: .baselineViewportFraction(0.4),
            visibleHeight: 800,
            contentCenterOffset: 45,
            firstBaselineOffset: 60
        )
        #expect(abs(topInset - 260) < 0.000_001)
    }
}
