import Foundation
import LyricsFoundation
import LyricsSettings

private let artworkMatchBonusKey = Lyrics.Metadata.Key("LyricsX.ArtworkMatchBonus")
private let isFromPlayerLyricsSourceKey = Lyrics.Metadata.Key("LyricsX.IsFromPlayerLyricsSource")
private let arrivedAfterPriorityWindowKey = Lyrics.Metadata.Key("LyricsX.ArrivedAfterPriorityWindow")
private let timeSinceFirstResultKey = Lyrics.Metadata.Key("LyricsX.TimeSinceFirstResult")

public extension Lyrics {
    var artworkMatchBonus: Double {
        get { (metadata.data[artworkMatchBonusKey] as? Double) ?? 0 }
        set { metadata.data[artworkMatchBonusKey] = newValue }
    }

    var arrivedAfterPriorityWindow: Bool {
        get { (metadata.data[arrivedAfterPriorityWindowKey] as? Bool) ?? false }
        set { metadata.data[arrivedAfterPriorityWindowKey] = newValue }
    }

    /// How long after the first result of its search went on screen this one
    /// arrived; infinite unless the automatic search noted it.
    var timeSinceFirstResult: TimeInterval {
        get { (metadata.data[timeSinceFirstResultKey] as? TimeInterval) ?? .infinity }
        set { metadata.data[timeSinceFirstResultKey] = newValue }
    }

    /// Whether the lines carry timing of their own, inline time tags or Apple
    /// Music's per-syllable timing.
    var hasWordTiming: Bool {
        LyricsSearchResultFeatures(attachmentTags: metadata.attachmentTags).contains(.wordTiming)
    }

    var isFromPlayerLyricsSource: Bool {
        (metadata.data[isFromPlayerLyricsSourceKey] as? Bool) ?? false
    }

    func markPlayerLyricsSource(playerBundleIdentifier: String?) {
        metadata.data[isFromPlayerLyricsSourceKey] = PlayerLyricsSourcePolicy.lyricsService(
            metadata.service,
            belongsToPlayerWithBundleIdentifier: playerBundleIdentifier
        )
    }

    func cacheQualityBeforeDisplay() {
        _ = quality
    }
}

public var lyricsSourceOrderingMode: LyricsSourceOrderingMode {
    @Dependency(\.settingsSnapshot) var settingsSnapshot
    return LyricsSourceOrderingMode(storedRawValue: settingsSnapshot.current.lyricsSources.lyricsSourceOrderingMode)
}

public func lyricsHasHigherPriority(_ new: Lyrics, over existing: Lyrics) -> Bool {
    let mode = lyricsSourceOrderingMode
    let newSourceIndex: Int
    let existingSourceIndex: Int
    if mode.usesSourcePriorityOrder {
        @Dependency(\.settingsSnapshot) var settingsSnapshot
        let normalizedOrder = settingsSnapshot.current.lyricsSources.lyricsSourcePriorityOrder.map { $0.lowercased() }
        newSourceIndex = sourcePriorityIndex(of: new, in: normalizedOrder)
        existingSourceIndex = sourcePriorityIndex(of: existing, in: normalizedOrder)
    } else {
        newSourceIndex = LyricsSourceOrderingPolicy.unlistedSourceIndex
        existingSourceIndex = LyricsSourceOrderingPolicy.unlistedSourceIndex
    }

    return LyricsSourceOrderingPolicy.hasHigherPriority(
        candidateQuality: effectiveQuality(new),
        candidateSourceIndex: newSourceIndex,
        comparedToQuality: effectiveQuality(existing),
        comparedToSourceIndex: existingSourceIndex,
        mode: mode
    )
}

private func sourcePriorityIndex(of lyrics: Lyrics, in normalizedOrder: [String]) -> Int {
    let source = (lyrics.metadata.service ?? "").lowercased()
    return normalizedOrder.firstIndex(of: source) ?? LyricsSourceOrderingPolicy.unlistedSourceIndex
}

public func effectiveQuality(_ lyrics: Lyrics) -> Double {
    let quality = lyrics.quality.isFinite ? lyrics.quality : 0
    return quality + effectiveArtworkBonus(lyrics) + effectivePlayerLyricsSourceBonus(lyrics)
}

/// None for another recording: its versions often share one cover.
public func effectiveArtworkBonus(_ lyrics: Lyrics) -> Double {
    @Dependency(\.settingsSnapshot) var settingsSnapshot
    guard settingsSnapshot.current.lyricsSources.artworkSimilarityBoostEnabled,
          !lyrics.isOfAnotherRecording else { return 0 }
    return lyrics.artworkMatchBonus
}

/// None for another recording: the playing app's source has those as well.
public func effectivePlayerLyricsSourceBonus(_ lyrics: Lyrics) -> Double {
    @Dependency(\.settingsSnapshot) var settingsSnapshot
    guard settingsSnapshot.current.lyricsSources.playerLyricsSourceBoostEnabled,
          lyrics.isFromPlayerLyricsSource, !lyrics.isOfAnotherRecording else { return 0 }
    return PlayerLyricsSourcePolicy.matchBonus
}
