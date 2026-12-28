import Foundation

/// Which lyric lines one timeline of a playing widget holds, when each of them
/// comes on, and when WidgetKit should ask for the next timeline.
///
/// The widget runs no code between timelines, so a line that starts after the
/// last one a timeline holds waits for the next timeline to show at all.
public enum WidgetTimelinePolicy {
    /// A line becoming the highlighted one.
    ///
    /// NotificationCenter switches entries on whole seconds, whatever their
    /// dates: 758 of 890 line changes on macOS 27.2 (2026-12-28) came within
    /// 0.3 s after one. Dates alone therefore leave each line up to half a
    /// second early or late. So `date` picks the second, and the change waits
    /// out the rest in its animation.
    public struct LineChange: Equatable, Sendable {
        /// The line's position in the snapshot's `lyricsLines`.
        public let lineIndex: Int
        /// The date of the line's timeline entry.
        public let date: Date
        /// How long the change waits once the entry is on: the fraction of a
        /// second `date` cannot express. Below one second, which leaves the
        /// animation room in the two seconds WidgetKit allows it.
        public let revealDelay: TimeInterval

        public init(lineIndex: Int, date: Date, revealDelay: TimeInterval = 0) {
            self.lineIndex = lineIndex
            self.date = date
            self.revealDelay = revealDelay
        }

        fileprivate var revealDate: Date {
            date.addingTimeInterval(revealDelay)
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

    /// How long before its whole second an entry is dated. The host switches
    /// on the first whole second after the date, so a date right on one could
    /// go either way.
    private static let wholeSecondMargin: TimeInterval = 0.25

    public static func refreshDate(forTimelineMadeAt now: Date) -> Date {
        now.addingTimeInterval(refreshInterval)
    }

    /// The line on now, dated `now`, and the lines that start within the
    /// window. Empty when no line falls in the window.
    ///
    /// `hostLag` is how long after a whole second a change with no
    /// `revealDelay` shows.
    public static func lineChanges(
        in widgetData: LyricsWidgetData,
        now: Date,
        hostLag: TimeInterval
    ) -> [LineChange] {
        let windowEnd = now.addingTimeInterval(window)
        let scheduledChanges = widgetData.lyricsLines.enumerated().map { lineIndex, line in
            lineChange(
                toLine: lineIndex,
                shownAt: widgetData.trackStartDate.addingTimeInterval(line.startTime),
                hostLag: hostLag
            )
        }

        var lineChanges: [LineChange] = []
        for (lineIndex, scheduledChange) in scheduledChanges.enumerated() {
            if scheduledChange.date > windowEnd {
                break
            }
            guard scheduledChange.date < now else {
                lineChanges.append(scheduledChange)
                continue
            }
            // Past lines are over, except the last of them, which is on now.
            // That may be a line up to a second ahead, whose whole second has
            // begun: the host has no other to switch on before the line is
            // due, and a new timeline takes about that long to show.
            if lineIndex + 1 < scheduledChanges.count, scheduledChanges[lineIndex + 1].date < now {
                continue
            }
            lineChanges.append(LineChange(lineIndex: lineIndex, date: now))
        }

        // Of two lines too close together, the later one has time to show.
        return lineChanges.enumerated().compactMap { position, lineChange in
            guard position + 1 < lineChanges.count else { return lineChange }
            let nextLineChange = lineChanges[position + 1]
            // Two entries for the same whole second would come on together.
            guard nextLineChange.date > lineChange.date else { return nil }
            let displayDuration = nextLineChange.revealDate.timeIntervalSince(lineChange.revealDate)
            return displayDuration < minimumDisplayDuration ? nil : lineChange
        }
    }

    private static func lineChange(toLine lineIndex: Int, shownAt showDate: Date, hostLag: TimeInterval) -> LineChange {
        let revealTime = showDate.timeIntervalSinceReferenceDate - hostLag
        let wholeSecond = revealTime.rounded(.down)
        return LineChange(
            lineIndex: lineIndex,
            date: Date(timeIntervalSinceReferenceDate: wholeSecond - wholeSecondMargin),
            revealDelay: revealTime - wholeSecond
        )
    }
}
