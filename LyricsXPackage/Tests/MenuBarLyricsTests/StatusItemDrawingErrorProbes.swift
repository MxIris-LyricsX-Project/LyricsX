import Foundation
import Testing
import StatusItemProbeSupport

/// The lyric line renders in a real status item without CoreGraphics
/// complaining and without triggering per-frame view redraws while moving.
///
/// It used to ask every context it drew into for its colour space through
/// `CGContext.colorSpace`, which is `CGBitmapContextGetColorSpace`. Of the
/// draws a status item makes per snapshot only the one into the snapshot
/// itself is a bitmap context; the others record into a display list, and
/// each of those logged "CGBitmapContextGetColorSpace: invalid context".
/// With pure `CALayer` rendering, initial setup runs `updateLayer()` during
/// settle and subsequent karaoke ticks update sublayers directly without
/// re-dirtying the view.
@Suite(.serialized)
struct StatusItemDrawingErrorProbes {
    @Test func lyricLineDrawsWithoutCoreGraphicsErrors() async throws {
        let report = try await StatusItemProbeHostLauncher.run { reportPath in
            StatusItemProbeRequest(
                content: StatusItemContent(lyrics: .menuBarMarqueeLabel, neighbors: .none),
                text: "Let It Go, let it go",
                scrollDriving: .karaoke,
                settleSeconds: 1,
                measuredSeconds: 2,
                reportPath: reportPath
            )
        }
        try #require(report.settleDrawCount > 0, "the lyric line never updated its layer during settle")
        try #require(report.positionUpdates.count > 0, "the karaoke progress never moved")
        let measuredDrawCount = report.drawCountsBySource.values.reduce(0, +)
        #expect(
            measuredDrawCount == 0,
            "karaoke progress triggered \(measuredDrawCount) view-level redraws during animation instead of pure CALayer updates"
        )
        let errorMessages = try #require(report.coreGraphicsErrorMessages, "the probe host could not read its own log")
        #expect(
            errorMessages.isEmpty,
            "CoreGraphics logged \(errorMessages.count) errors while the lyric line drew, the first: \(errorMessages.first ?? "")"
        )
    }
}
