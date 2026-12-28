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
        let lineChanges = WidgetTimelinePolicy.lineChanges(in: widgetData, now: now, hostLag: 0)

        let startedLines = lineChanges.filter { $0.date <= now.addingTimeInterval(nextTimelineShows) }.map(\.lineIndex)
        #expect(startedLines == Array(100 ... 100 + Int(nextTimelineShows)))
    }

    @Test("the line on now comes first, dated now, and earlier ones are left out")
    func currentLineComesFirst() {
        let widgetData = snapshot(lineStartTimes: [0, 5, 10, 15], playbackPosition: 12)
        let lineChanges = WidgetTimelinePolicy.lineChanges(in: widgetData, now: now, hostLag: 0)

        #expect(lineChanges.map(\.lineIndex) == [2, 3])
        #expect(lineChanges.first == .init(lineIndex: 2, date: now))
    }

    @Test("the last line stays on after it started")
    func lastLineStaysOn() {
        let widgetData = snapshot(lineStartTimes: [0, 5], playbackPosition: 60)
        let lineChanges = WidgetTimelinePolicy.lineChanges(in: widgetData, now: now, hostLag: 0)

        #expect(lineChanges == [.init(lineIndex: 1, date: now)])
    }

    @Test("a line shows as it starts, on whatever fraction of a second", arguments: [10.0, 10.05, 10.15, 10.3, 10.99])
    func lineShowsAsItStarts(lineStartTime: TimeInterval) throws {
        let widgetData = snapshot(lineStartTimes: [0, lineStartTime], playbackPosition: 0)
        let lineChanges = WidgetTimelinePolicy.lineChanges(in: widgetData, now: now, hostLag: 0.15)

        let lineChange = try #require(lineChanges.last)
        #expect(lineChange.lineIndex == 1)
        #expect(abs(shownTime(of: lineChange, hostLag: 0.15) - lineStartTime) < 0.001)
        #expect((0 ..< 1).contains(lineChange.revealDelay))
    }

    @Test("a snapshot taken earlier counts the time since")
    func olderSnapshotCountsTheTimeSince() throws {
        let widgetData = snapshot(lineStartTimes: [0, 10], playbackPosition: 2, age: 5)
        let lineChanges = WidgetTimelinePolicy.lineChanges(in: widgetData, now: now, hostLag: 0.15)

        let lineChange = try #require(lineChanges.last)
        #expect(lineChange.lineIndex == 1)
        #expect(abs(shownTime(of: lineChange, hostLag: 0.15) - 3) < 0.001)
    }

    @Test(
        "of two lines too close together only the later one is kept",
        arguments: [
            // On the same whole second, and on either side of one.
            (10.2, 10.22),
            (10.9, 11.1),
        ]
    )
    func linesTooCloseTogetherKeepTheLater(earlierStartTime: TimeInterval, laterStartTime: TimeInterval) {
        let widgetData = snapshot(lineStartTimes: [0, earlierStartTime, laterStartTime, 20], playbackPosition: 5)
        let lineChanges = WidgetTimelinePolicy.lineChanges(in: widgetData, now: now, hostLag: 0)

        #expect(lineChanges.map(\.lineIndex) == [0, 2, 3])
    }

    @Test("lines a second apart all stay, whatever fraction of a second they start on")
    func linesASecondApartAllStay() {
        let laterStartTimes = (0 ..< 20).map { 5 + TimeInterval($0) * 1.01 }
        let widgetData = snapshot(lineStartTimes: [0] + laterStartTimes, playbackPosition: 0)
        let lineChanges = WidgetTimelinePolicy.lineChanges(in: widgetData, now: now, hostLag: 0.15)

        #expect(lineChanges.map(\.lineIndex) == Array(0 ... 20))
    }

    @Test("a line due before the next whole second is on now already")
    func lineDueBeforeTheNextSecondIsOnNow() {
        // Waiting for the next second would bring it late, and the new
        // timeline takes about a second to show anyway.
        let widgetData = snapshot(lineStartTimes: [0, 10.9, 20], playbackPosition: 10)
        let lineChanges = WidgetTimelinePolicy.lineChanges(in: widgetData, now: now, hostLag: 0.15)

        #expect(lineChanges.map(\.lineIndex) == [1, 2])
        #expect(lineChanges.first == .init(lineIndex: 1, date: now))
    }

    /// When the line shows, in seconds after `now`: the host switches to its
    /// entry on the first whole second after the entry's date.
    private func shownTime(of lineChange: WidgetTimelinePolicy.LineChange, hostLag: TimeInterval) -> TimeInterval {
        let switchTime = lineChange.date.timeIntervalSinceReferenceDate.rounded(.up)
        return switchTime + hostLag + lineChange.revealDelay - now.timeIntervalSinceReferenceDate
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
