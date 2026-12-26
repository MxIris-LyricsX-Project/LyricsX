import Testing
import StatusItemProbeSupport

/// Exercises the shipped fixed-length `NSStatusItem` + `MenuBarLyricsContentView`
/// container inside a real, bundled, Launch Services–launched app:
/// - Positive `statusItem.length` sizes `NSStatusBarButton` without manually
///   writing `button.frame`, avoiding geometry fighting on app activation.
/// - Hit-testing inside the real flipped `NSStatusBarButton` passes lyrics
///   clicks straight to the button while routing clicks on mounted playback
///   buttons to those buttons.
/// - Repeated idempotent layout refreshes plus karaoke animation trigger zero
///   view-level redraws.
@Suite(.serialized)
struct StatusItemFixedLengthProbes {
    @Test func fixedLengthContentViewSizesHitTestsAndAnimatesWithoutRedraws() async throws {
        let report = try await StatusItemProbeHostLauncher.run(as: StatusItemFixedLengthReport.self) { reportPath in
            .fixedLengthContentView(reportPath: reportPath)
        }
        print("""
        [status item fixed length] flipped=\(report.buttonIsFlipped), \
        lyricsOnly=\(report.lyricsOnlyButtonWidth)x\(report.lyricsOnlyButtonHeight) (\(report.lyricsOnlySubviewCount) subviews), \
        withControls=\(report.withControlsButtonWidth)x\(report.withControlsButtonHeight) (\(report.withControlsSubviewCount) subviews), \
        moves=\(report.karaokeMoveCount), draws=\(report.drawsDuringIdempotentRefreshAndAnimation)
        """)
        try #require(report.problem == nil, "Fixed-length probe failed: \(report.problem ?? "")")
        #expect(report.lyricsOnlyButtonWidth == 183)
        #expect(report.lyricsOnlyButtonHeight > 0)
        #expect(report.lyricsOnlySubviewCount == 1)
        #expect(report.lyricsAreaHitIsButtonWhenHidden)

        #expect(report.withControlsButtonWidth == 269)
        #expect(report.withControlsButtonHeight > 0)
        #expect(report.withControlsSubviewCount == 4)
        #expect(report.lyricsAreaHitIsButtonWhenShown)
        #expect(report.controlButtonHitsMatched)

        #expect(report.karaokeMoveCount >= 3, "expected karaoke progress to advance across multiple ticks inside MenuBarLyricsContentView")
        #expect(
            report.drawsDuringIdempotentRefreshAndAnimation == 0,
            "idempotent refreshes or animation triggered \(report.drawsDuringIdempotentRefreshAndAnimation) view redraws"
        )
    }
}
