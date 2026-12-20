import Foundation
import LyricsKit

/// A search result's score as the Search Lyrics panel shows it: the score it
/// was ranked by, and — set apart, so a boosted row does not just look
/// inexplicably good — the part of that score the boosts contributed.
public struct LyricsSearchResultScoreText: Equatable, Sendable {
    /// The score the result was ranked by, to two decimals.
    public var score: String
    /// The part of `score` the boosts contributed, signed and to two
    /// decimals, or nil when they add nothing.
    public var bonus: String?
}

extension LyricsSearchResultScoreText {
    /// - Parameters:
    ///   - score: The score the result was ranked by, boosts included.
    ///   - bonus: The sum of the boosts within `score`. One sum rather than one
    ///     figure per boost: which source a row comes from shows beside it.
    public init(score: Double, bonus: Double) {
        self.init(
            score: String(format: "%.2f", score),
            bonus: bonus == 0 ? nil : String(format: "%+.2f", bonus)
        )
    }
}

/// What a search result's lyrics carry beyond plain timed lines, shown as tags
/// beside the selected result.
public struct LyricsSearchResultFeatures: OptionSet, Sendable {
    public let rawValue: Int

    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    /// Timing within the lines: inline time tags, or Apple Music's
    /// per-syllable timing.
    public static let wordTiming = LyricsSearchResultFeatures(rawValue: 1 << 0)
    /// A translation into any language.
    public static let translation = LyricsSearchResultFeatures(rawValue: 1 << 1)

    /// - Parameter attachmentTags: The kinds of attachment the lyrics' lines
    ///   carry, as `Lyrics.Metadata.attachmentTags` gathers them.
    public init(attachmentTags: Set<LyricsLine.Attachments.Tag>) {
        var features: LyricsSearchResultFeatures = []
        if attachmentTags.contains(.timetag) || attachmentTags.contains(.synchronizedTextTiming) {
            features.insert(.wordTiming)
        }
        if attachmentTags.contains(where: \.isTranslation) {
            features.insert(.translation)
        }
        self = features
    }
}

extension LyricsProviders.ServiceID {
    /// The source a result's `metadata.service` names, or nil for a name no
    /// service has. That field holds the name each provider writes for itself,
    /// which is spelled out separately from `displayName` and matched against
    /// it here; the tests keep the two in step.
    public init?(serviceName: String) {
        guard let serviceIdentifier = Self.allCases.first(where: { $0.displayName == serviceName }) else {
            return nil
        }
        self = serviceIdentifier
    }
}
