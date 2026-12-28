import Foundation
import Testing
@testable import LyricsWidgetShared

@Suite("Widget timeline policy")
struct WidgetTimelinePolicyTests {
    private let now = Date(timeIntervalSinceReferenceDate: 820_140_000)

    @Test("every line that starts before the next timeline shows is in this one")
    func linesReachTheNextTimeline() {
        // What chronod did on macOS 27.2 on 2026-12-28: no refresh within
        // 60 s of the timeline being made, up to 4.9 s more before it starts
        // one, and 1–2 s to render it.
        let earliestRefresh: TimeInterval = 60
        let longestStartDelay: TimeInterval = 5
        let longestRenderTime: TimeInterval = 2

        let requestedRefresh = WidgetTimelinePolicy.refreshDate(forTimelineMadeAt: now).timeIntervalSince(now)
        let nextTimelineShows = max(requestedRefresh, earliestRefresh) + longestStartDelay + longestRenderTime

        let widgetData = snapshot(lineStartTimes: (0 ..< 300).map(TimeInterval.init), playbackPosition: 100)
        let lineChanges = WidgetTimelinePolicy.lineChanges(in: widgetData, now: now, schedulingCompensation: 0)

        let startedLines = lineChanges.filter { $0.date <= now.addingTimeInterval(nextTimelineShows) }.map(\.lineIndex)
        #expect(startedLines == Array(100 ... 100 + Int(nextTimelineShows)))
    }

    @Test("the line on now comes first, dated now, and earlier ones are left out")
    func currentLineComesFirst() {
        let widgetData = snapshot(lineStartTimes: [0, 5, 10, 15], playbackPosition: 12)
        let lineChanges = WidgetTimelinePolicy.lineChanges(in: widgetData, now: now, schedulingCompensation: 0)

        #expect(lineChanges == [
            .init(lineIndex: 2, date: now),
            .init(lineIndex: 3, date: now.addingTimeInterval(3)),
        ])
    }

    @Test("a snapshot taken earlier counts the time since")
    func olderSnapshotCountsTheTimeSince() {
        let widgetData = snapshot(lineStartTimes: [0, 10], playbackPosition: 2, age: 5)
        let lineChanges = WidgetTimelinePolicy.lineChanges(in: widgetData, now: now, schedulingCompensation: 0.8)

        #expect(lineChanges.map(\.lineIndex) == [0, 1])
        #expect(abs(lineChanges[1].date.timeIntervalSince(now) - 2.2) < 0.001)
    }

    @Test("of two lines too close together only the later one is kept")
    func linesTooCloseTogetherKeepTheLater() {
        let widgetData = snapshot(lineStartTimes: [0, 10, 10.02, 20], playbackPosition: 5)
        let lineChanges = WidgetTimelinePolicy.lineChanges(in: widgetData, now: now, schedulingCompensation: 0)

        #expect(lineChanges.map(\.lineIndex) == [0, 2, 3])
    }

    @Test("the last line stays on after it started")
    func lastLineStaysOn() {
        let widgetData = snapshot(lineStartTimes: [0, 5], playbackPosition: 60)
        let lineChanges = WidgetTimelinePolicy.lineChanges(in: widgetData, now: now, schedulingCompensation: 0)

        #expect(lineChanges == [.init(lineIndex: 1, date: now)])
    }

    private func snapshot(
        lineStartTimes: [TimeInterval],
        playbackPosition: TimeInterval,
        age: TimeInterval = 0
    ) -> LyricsWidgetData {
        LyricsWidgetData(
            trackTitle: "Song",
            artist: "Artist",
            albumName: nil,
            backgroundColor: nil,
            lyricsLines: lineStartTimes.map { LyricsLineEntry(text: "Line", translation: nil, startTime: $0, endTime: nil) },
            currentLineIndex: 0,
            isPlaying: true,
            timestamp: now.addingTimeInterval(-age),
            playbackPosition: playbackPosition,
            showsTranslation: false
        )
    }
}
