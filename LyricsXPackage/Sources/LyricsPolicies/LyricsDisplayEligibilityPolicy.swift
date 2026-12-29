import Foundation

/// Decides whether an arriving search result may take over the screen.
///
/// Entering the candidate pool and taking the screen are separate questions:
/// every result that survives the search filters is a candidate the user may
/// switch onto by hand, while only some of them are allowed to replace what is
/// already being read. This policy answers the second question alone.
public enum LyricsDisplayEligibilityPolicy {
    /// - Parameters:
    ///   - selectionIsPinned: the user picked a candidate by hand, so nothing
    ///     may move the screen on its own.
    ///   - candidateIsTooLate: the result reached us after the window for
    ///     swaps closed, and `lateResultMayReplaceDisplayed` makes no exception
    ///     for it. It still belongs in the pool, but by then the user has been
    ///     reading the displayed lyrics for seconds.
    ///   - displayedIsRecovered: whether the lyrics currently on screen came
    ///     from name recovery, or `nil` when nothing is displayed yet.
    ///   - candidateIsRecovered: whether the arriving result came from name
    ///     recovery. Recovery re-searches with the track's native-script name,
    ///     so its results supersede localized-name ones outright — and are
    ///     never superseded by them, whatever the quality scores say.
    ///   - candidateOutranksDisplayed: the quality/source comparison between
    ///     the two, consulted only within the same recovery tier.
    public static func shouldReplaceDisplayed(
        selectionIsPinned: Bool,
        candidateIsTooLate: Bool,
        displayedIsRecovered: Bool?,
        candidateIsRecovered: Bool,
        candidateOutranksDisplayed: Bool
    ) -> Bool {
        if selectionIsPinned {
            return false
        }
        if candidateIsTooLate {
            return false
        }
        guard let displayedIsRecovered else {
            // Nothing on screen: anything that got this far is an improvement.
            return true
        }
        if candidateIsRecovered != displayedIsRecovered {
            return candidateIsRecovered
        }
        return candidateOutranksDisplayed
    }

    /// How long after the first result went on screen a late one may still
    /// bring the word timing the displayed lyrics lack.
    public static let lateWordTimingLimit: TimeInterval = 30

    /// Whether a result that missed the priority window may be considered for
    /// the screen all the same.
    ///
    /// One slow server is enough to miss a window of seconds, and lyrics that
    /// follow the voice are worth one change in the middle of a song where a
    /// slightly better match is not. It stays at one change: once the lyrics on
    /// screen have word timing, no late result replaces them.
    public static func lateResultMayReplaceDisplayed(
        candidateHasWordTiming: Bool,
        displayedHasWordTiming: Bool,
        timeSinceFirstResult: TimeInterval
    ) -> Bool {
        candidateHasWordTiming
            && !displayedHasWordTiming
            && timeSinceFirstResult <= lateWordTimingLimit
    }
}
