import ImageIO
import WidgetKit
import LyricsWidgetShared

/// Builds every widget's timeline from the snapshot the app writes.
///
/// The widget has no settings of its own, on purpose: anything it can show
/// two ways, such as translations, follows a setting in the app that comes in
/// the snapshot. WidgetKit splits a reload the app asks for into one request
/// per widget configuration and runs one every five seconds, so each widget
/// edited into a configuration of its own put the others five seconds behind.
/// Documentations/Internal/DesktopWidget.md has the measurements.
@Loggable(subsystem: "com.JH.LyricsX.diagnostics", category: "LyricsTimelineProvider")
struct LyricsTimelineProvider: TimelineProvider {
    #if DEBUG
    private static let groupIdentifier = "D5Q73692VW.group.dev.JH.LyricsX"
    #else
    private static let groupIdentifier = "D5Q73692VW.group.com.JH.LyricsX"
    #endif

    /// Empirical compensation for the latency between WidgetKit's
    /// `entry.date` firing and the desktop actually picking up the new
    /// rendered snapshot. We pull every future entry forward by this
    /// much so the visible line transition lands close to the actual
    /// lyric timing instead of trailing it.
    ///
    /// On macOS 27.2 (2026-10-18) NotificationCenter switched to each entry
    /// a median 0.78 s after its date: 36 line changes per widget size, nine
    /// in ten between 0.22 s and 1.24 s. 0.8 s centres the line change on
    /// the lyric. The spread is beyond any compensation: the host fires on
    /// timers the system coalesces, often onto the next whole second.
    ///
    /// Override at runtime without recompiling, in the app group's
    /// preferences inside its container, the file the widget reads its
    /// snapshot from (a plain `defaults write <group>` writes to
    /// ~/Library/Preferences, which the sandboxed widget never reads):
    ///   defaults write ~/Library/Group\ Containers/D5Q73692VW.group.com.JH.LyricsX/Library/Preferences/D5Q73692VW.group.com.JH.LyricsX \
    ///       WidgetSchedulingCompensationMs -int 900
    /// (use the `dev.JH.LyricsX` group for Debug builds)
    /// then nudge the widget (re-add it, or toggle Apple Music) so
    /// WidgetKit pulls a fresh timeline.
    private static let defaultWidgetSchedulingCompensationMs = 800
    private static let compensationOverrideKey = "WidgetSchedulingCompensationMs"

    private static var widgetSchedulingCompensation: TimeInterval {
        let overrideMs = UserDefaults(suiteName: groupIdentifier)?
            .object(forKey: compensationOverrideKey) as? Int
        return TimeInterval(overrideMs ?? defaultWidgetSchedulingCompensationMs) / 1000
    }

    private let dataStore: WidgetDataStore

    init() {
        self.dataStore = WidgetDataStore(groupIdentifier: Self.groupIdentifier)
    }

    func placeholder(in context: Context) -> LyricsTimelineEntry {
        LyricsTimelineEntry(
            date: Date(),
            trackTitle: "Song Title",
            artist: "Artist",
            albumName: "Album",
            backgroundColor: CodableColor(red: 0.15, green: 0.15, blue: 0.25, alpha: 1.0),
            coverImage: nil,
            lyricsLines: [
                LyricsLineEntry(text: "Lyrics will appear here", translation: nil, startTime: 0, endTime: nil),
            ],
            highlightedLineIndex: 0,
            isPlaying: true,
            showsTranslation: false,
            isEmpty: false
        )
    }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (LyricsTimelineEntry) -> Void) {
        let entry = buildCurrentEntry(at: Date())
        #log(.info, "[LXWG][Provider] snapshot returned (isEmpty=\(entry.isEmpty, privacy: .public), isPlaying=\(entry.isPlaying, privacy: .public), highlight=\(entry.highlightedLineIndex, privacy: .public))")
        completion(entry)
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<LyricsTimelineEntry>) -> Void) {
        completion(makeTimeline())
    }

    private func makeTimeline() -> Timeline<LyricsTimelineEntry> {
        let snapshot = dataStore.read()
        #log(.info, "[LXWG][Provider] getTimeline(in:) called (hasData=\(snapshot != nil, privacy: .public), isPlaying=\(snapshot?.isPlaying ?? false, privacy: .public), playbackPosition=\(snapshot?.playbackPosition ?? -1, privacy: .public), lineIndex=\(snapshot?.currentLineIndex ?? -1, privacy: .public), lines=\(snapshot?.lyricsLines.count ?? 0, privacy: .public))")

        guard let widgetData = snapshot, widgetData.isPlaying else {
            // Not playing or no data: single static entry
            let entry = buildCurrentEntry(at: Date())
            #log(.info, "[LXWG][Provider] static branch → 1 entry (reason=\(snapshot == nil ? "noData" : "paused", privacy: .public))")
            return Timeline(entries: [entry], policy: .never)
        }

        // Build time-driven entries from lyrics lines
        let coverImage = loadCoverImage()
        let schedulingCompensation = Self.widgetSchedulingCompensation

        // Every timeline is laid out afresh from the latest snapshot, so the
        // error between WidgetKit's clock and playback cannot build up past
        // the length of one. `WidgetTimelinePolicy` has the lengths.
        let now = Date()
        let refreshDate = WidgetTimelinePolicy.refreshDate(forTimelineMadeAt: now)
        let entries = WidgetTimelinePolicy.lineChanges(
            in: widgetData,
            now: now,
            schedulingCompensation: schedulingCompensation
        ).map { lineChange in
            LyricsTimelineEntry(
                date: lineChange.date,
                trackTitle: widgetData.trackTitle,
                artist: widgetData.artist,
                albumName: widgetData.albumName,
                backgroundColor: widgetData.backgroundColor,
                coverImage: coverImage,
                lyricsLines: widgetData.lyricsLines,
                highlightedLineIndex: lineChange.lineIndex,
                isPlaying: widgetData.isPlaying,
                showsTranslation: widgetData.showsTranslation,
                isEmpty: false
            )
        }

        if entries.isEmpty {
            let entry = buildCurrentEntry(at: now)
            #log(.info, "[LXWG][Provider] dynamic branch produced 0 entries → fallback static (1 entry, refresh after window)")
            return Timeline(entries: [entry], policy: .after(refreshDate))
        }

        let firstDate = entries.first?.date.timeIntervalSince(now) ?? 0
        let lastDate = entries.last?.date.timeIntervalSince(now) ?? 0
        let preview = entries.prefix(8).map { entry in
            String(format: "@+%.2fs#%d", entry.date.timeIntervalSince(now), entry.highlightedLineIndex)
        }.joined(separator: " ")
        #log(.info, "[LXWG][Provider] dynamic branch → \(entries.count, privacy: .public) entries (window=\(WidgetTimelinePolicy.window, privacy: .public)s), first=+\(firstDate, privacy: .public)s last=+\(lastDate, privacy: .public)s, compensation=\(schedulingCompensation, privacy: .public)s, preview=\(preview, privacy: .public)")
        return Timeline(entries: entries, policy: .after(refreshDate))
    }

    /// The album cover the app wrote, decoded once for a whole timeline. Every
    /// entry used to read and decode the file again as it was rendered, and a
    /// reload renders every entry of every widget size before any of them
    /// shows.
    private func loadCoverImage() -> CGImage? {
        guard let coverURL = dataStore.coverURL,
              let imageSource = CGImageSourceCreateWithURL(coverURL as CFURL, nil)
        else {
            return nil
        }
        let options = [kCGImageSourceShouldCacheImmediately: true] as CFDictionary
        return CGImageSourceCreateImageAtIndex(imageSource, 0, options)
    }

    private func buildCurrentEntry(at date: Date) -> LyricsTimelineEntry {
        guard let widgetData = dataStore.read() else {
            return .empty
        }

        return LyricsTimelineEntry(
            date: date,
            trackTitle: widgetData.trackTitle,
            artist: widgetData.artist,
            albumName: widgetData.albumName,
            backgroundColor: widgetData.backgroundColor,
            coverImage: loadCoverImage(),
            lyricsLines: widgetData.lyricsLines,
            highlightedLineIndex: widgetData.currentLineIndex,
            isPlaying: widgetData.isPlaying,
            showsTranslation: widgetData.showsTranslation,
            isEmpty: false
        )
    }
}
