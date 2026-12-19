import CoreGraphics
import Foundation
import Testing
import StatusItemProbeSupport

/// A long line must scroll as smoothly as MarqueeLabel's, for less CPU and
/// zero per-frame view-level redraws, measured in a real status item of a real
/// app.
///
/// The reference is MarqueeLabel's own motion: a display-rate
/// `animator().frame` animation that moves its field one whole point per
/// frame on a 60 Hz display. `MenuBarMarqueeLabel` moves at up to 60 frames a
/// second in whole device pixels by updating its `CALayer` sublayers without
/// calling `needsDisplay`, so the active display composites its live
/// `CAContext` on the GPU without waking AppKit's background replicant
/// snapshots (zero view redraws per move, both alone and beside playback
/// buttons). Absolute CPU is a property of the machine, so the CPU assertion
/// remains relative while zero redraws are asserted directly.
@Suite(.serialized)
struct StatusItemScrollCostProbes {
    private static let longLine = "终于做了这个决定，别人怎么说我不理，要随着我的心，大步踏出去"

    @Test func scrollsAsSmoothlyAsTheTextFieldForLessCPU() async throws {
        var textFieldReports: [StatusItemProbeReport] = []
        var marqueeLabelReports: [StatusItemProbeReport] = []
        for _ in 0 ..< Self.launchesPerRendering {
            try textFieldReports.append(await Self.measure(.marqueeTextField, scrollDriving: .marqueeAnimation, neighbors: .none))
            try marqueeLabelReports.append(await Self.measure(.menuBarMarqueeLabel, scrollDriving: .ownTiming, neighbors: .none))
        }
        let textField = Self.median(of: textFieldReports)
        let marqueeLabel = Self.median(of: marqueeLabelReports)
        print("""
        [status item scroll] medians of \(Self.launchesPerRendering): text field \(String(format: "%.1f", textField.cpuShare * 100))% CPU, \
        MenuBarMarqueeLabel \(String(format: "%.1f", marqueeLabel.cpuShare * 100))% CPU
        """)
        #expect(
            marqueeLabel.movesPerSecond >= textField.movesPerSecond * 0.9,
            "MenuBarMarqueeLabel moved \(marqueeLabel.movesPerSecond) times a second, the text field \(textField.movesPerSecond)"
        )
        #expect(
            marqueeLabel.medianStep <= textField.medianStep + 0.5,
            "MenuBarMarqueeLabel moved \(marqueeLabel.medianStep) pt a frame, the text field \(textField.medianStep) pt"
        )
        for (launchIndex, report) in marqueeLabelReports.enumerated() {
            let totalDrawCount = report.drawCountsBySource.values.reduce(0, +)
            #expect(
                totalDrawCount == 0,
                "MenuBarMarqueeLabel launch \(launchIndex + 1) triggered \(totalDrawCount) view redraws instead of pure CALayer updates"
            )
        }
        #expect(
            marqueeLabel.cpuShare < textField.cpuShare,
            "MenuBarMarqueeLabel cost \(marqueeLabel.cpuShare * 100)% CPU scrolling, the text field \(textField.cpuShare * 100)%"
        )
    }

    /// The item as shipped, with the three playback buttons.
    @Test func reportsTheCostBesideThePlaybackButtons() async throws {
        _ = try await Self.measure(.marqueeTextField, scrollDriving: .marqueeAnimation, neighbors: .playbackButtons)
        let marqueeReport = try await Self.measure(.menuBarMarqueeLabel, scrollDriving: .ownTiming, neighbors: .playbackButtons)
        try #require(marqueeReport.positionUpdates.count > 0, "MenuBarMarqueeLabel beside playback buttons never scrolled")
        let totalDrawCount = marqueeReport.drawCountsBySource.values.reduce(0, +)
        #expect(
            totalDrawCount == 0,
            "MenuBarMarqueeLabel beside playback buttons triggered \(totalDrawCount) view redraws instead of pure CALayer updates"
        )
    }

    /// A single launch's CPU share swings by about five points either way —
    /// as much as the margin being measured — so the comparison takes the
    /// median of a few.
    private static let launchesPerRendering = 3

    private struct MedianMeasurement {
        let cpuShare: Double
        let movesPerSecond: Double
        let medianStep: CGFloat
        let drawsPerMove: Double
    }

    private static func median(of reports: [StatusItemProbeReport]) -> MedianMeasurement {
        func middle<Value: Comparable>(_ values: [Value]) -> Value {
            values.sorted()[values.count / 2]
        }
        return MedianMeasurement(
            cpuShare: middle(reports.map(\.shareOfOneCore)),
            movesPerSecond: middle(reports.map(\.movesPerSecond)),
            medianStep: middle(reports.map(\.medianStep)),
            drawsPerMove: middle(reports.map { Double($0.drawCountsBySource.values.reduce(0, +)) / Double(max(1, $0.positionUpdates.count)) })
        )
    }

    private static func measure(
        _ lyrics: LyricsRendering,
        scrollDriving: ScrollDriving,
        neighbors: StatusItemNeighbors
    ) async throws -> StatusItemProbeReport {
        let content = StatusItemContent(lyrics: lyrics, neighbors: neighbors)
        let report = try await StatusItemProbeHostLauncher.run { reportPath in
            StatusItemProbeRequest(
                content: content,
                text: longLine,
                scrollDriving: scrollDriving,
                settleSeconds: 1.5,
                measuredSeconds: 4,
                reportPath: reportPath
            )
        }
        let drawBreakdown = report.drawCountsBySource
            .sorted { $0.key < $1.key }
            .map { "\($0.key) \($0.value)" }
            .joined(separator: ", ")
        print("""
        [status item scroll] \(content) \(scrollDriving): \(String(format: "%.1f", report.shareOfOneCore * 100))% CPU, \
        \(String(format: "%.1f", report.movesPerSecond)) moves/s of \(String(format: "%.2f", report.medianStep)) pt, \
        \(String(format: "%.1f", report.drawsPerSecond)) draws/s [\(drawBreakdown)]
        """)
        return report
    }
}
