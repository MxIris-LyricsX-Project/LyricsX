import Foundation

/// Which lyric lines one timeline of a playing widget holds, when each of them
/// comes on, and when WidgetKit should ask for the next timeline.
///
/// The widget runs no code between timelines, so a line that starts after the
/// last one a timeline holds waits for the next timeline to show at all.
public enum WidgetTimelinePolicy {
    /// A line becoming the highlighted one.
    public struct LineChange: Equatable, Sendable {
        /// The line's position in the snapshot's `lyricsLines`.
        public let lineIndex: Int
        public let date: Date

        public init(lineIndex: Int, date: Date) {
            self.lineIndex = lineIndex
            self.date = date
        }
    }

    /// How long after it is made a timeline asks for the next one.
    ///
    /// chronod runs no refresh sooner than 60 s after the timeline was made,
    /// whatever date the timeline asks for: 88 of 88 refreshes on macOS 27.2
    /// (2026-12-28) were scheduled for 59–60 s, though every one of those
    /// timelines had asked for 45 s.
    public static let refreshInterval: TimeInterval = 60

    /// How far ahead a timeline holds lines: past the moment the next
    /// timeline shows. After the 60 s above chronod takes up to 5 s to start
    /// the refresh and 1–2 s to render it, so the next timeline shows 64–67 s
    /// after this one was made. A window of 60 s left every line that started
    /// in between waiting for it, 2–3 s late, once a minute.
    ///
    /// Not longer than it has to be: WidgetKit renders every entry in every
    /// widget size before a reload shows any of them.
    public static let window: TimeInterval = 75

    /// Lines on screen for less than this are left out. LRC files often hold
    /// neighbouring lines with nearly the same start time (chorus repeats,
    /// two-language tracks split into two lines, typos), some only 20 ms
    /// apart, and WidgetKit cannot show a change that short.
    public static let minimumDisplayDuration: TimeInterval = 0.4

    public static func refreshDate(forTimelineMadeAt now: Date) -> Date {
        now.addingTimeInterval(refreshInterval)
    }

    /// The line on now, dated `now`, and the lines that start within the
    /// window, each `schedulingCompensation` before it is sung. Empty when no
    /// line falls in the window.
    public static func lineChanges(
        in widgetData: LyricsWidgetData,
        now: Date,
        schedulingCompensation: TimeInterval
    ) -> [LineChange] {
        let windowEnd = now.addingTimeInterval(window)
        let changeDates = widgetData.lyricsLines.map { line in
            widgetData.trackStartDate.addingTimeInterval(line.startTime - schedulingCompensation)
        }

        var lineChanges: [LineChange] = []
        for (lineIndex, changeDate) in changeDates.enumerated() {
            if changeDate > windowEnd {
                break
            }
            // Past lines are over, except the last of them, which is on now.
            if changeDate < now, lineIndex + 1 < changeDates.count, changeDates[lineIndex + 1] < now {
                continue
            }
            lineChanges.append(LineChange(lineIndex: lineIndex, date: max(changeDate, now)))
        }

        // Of two lines too close together, the later one has time to show.
        return lineChanges.enumerated().compactMap { position, lineChange in
            guard position + 1 < lineChanges.count else { return lineChange }
            let displayDuration = lineChanges[position + 1].date.timeIntervalSince(lineChange.date)
            return displayDuration < minimumDisplayDuration ? nil : lineChange
        }
    }
}
