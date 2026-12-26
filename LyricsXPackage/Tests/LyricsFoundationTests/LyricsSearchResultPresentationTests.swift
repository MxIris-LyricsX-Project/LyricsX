import Testing
import LyricsFoundation
@testable import LyricsPolicies

struct LyricsSearchResultPresentationTests {
    // MARK: - Score

    @Test func theScoreShowsTheRankingScoreToTwoDecimals() {
        let scoreText = LyricsSearchResultScoreText(score: 1.2381, bonus: 0.25)

        #expect(scoreText.score == "1.24")
    }

    @Test func noBonusIsShownWhenTheBonusesAddNothing() {
        let scoreText = LyricsSearchResultScoreText(score: 0.78, bonus: 0)

        #expect(scoreText == LyricsSearchResultScoreText(score: "0.78", bonus: nil))
    }

    @Test func aPositiveBonusIsShownWithAPlusSignToTwoDecimals() {
        let scoreText = LyricsSearchResultScoreText(score: 1.24, bonus: 0.25)

        #expect(scoreText.bonus == "+0.25")
    }

    @Test func aNegativeBonusIsShownWithAMinusSignToTwoDecimals() {
        let scoreText = LyricsSearchResultScoreText(score: 0.4, bonus: -0.1)

        #expect(scoreText.bonus == "-0.10")
    }

    // MARK: - Features

    @Test func lyricsWithInlineTimeTagsAreMarkedAsWordTimed() {
        let features = LyricsSearchResultFeatures(attachmentTags: [.timetag])

        #expect(features == .wordTiming)
    }

    @Test func lyricsWithAppleMusicSyllableTimingAreMarkedAsWordTimed() {
        let features = LyricsSearchResultFeatures(attachmentTags: [.synchronizedTextTiming])

        #expect(features == .wordTiming)
    }

    @Test func lyricsWithATranslationAreMarkedAsTranslated() {
        let featuresWithLanguage = LyricsSearchResultFeatures(attachmentTags: [.translation(languageCode: "zh-Hans"), .furigana])
        // An LRC file's translation often names no language.
        let featuresWithoutLanguage = LyricsSearchResultFeatures(attachmentTags: [.translation()])

        #expect(featuresWithLanguage == .translation)
        #expect(featuresWithoutLanguage == .translation)
    }

    @Test func lyricsWithWordTimingAndATranslationCarryBoth() {
        let features = LyricsSearchResultFeatures(attachmentTags: [.timetag, .translation()])

        #expect(features == [.wordTiming, .translation])
    }

    @Test func lyricsWithoutAttachmentsCarryNoFeatures() {
        let features = LyricsSearchResultFeatures(attachmentTags: [])

        #expect(features.isEmpty)
    }

    // MARK: - Source

    /// What each provider writes into `metadata.service` (its own `static let
    /// service`, spelled out separately from `ServiceID.displayName`), and the
    /// source it has to come back as.
    static let providerServiceNames: [(serviceName: String, serviceIdentifier: LyricsProviders.ServiceID)] = [
        ("QQMusic", .qq),
        ("Kugou", .kugou),
        ("NetEase", .netease),
        ("Musixmatch", .musixmatch),
        ("LRCLIB", .lrclib),
        ("Apple Music", .appleMusic),
    ]

    @Test(arguments: providerServiceNames)
    func everySourceIsFoundFromTheNameItsResultsCarry(serviceName: String, serviceIdentifier: LyricsProviders.ServiceID) {
        #expect(LyricsProviders.ServiceID(serviceName: serviceName) == serviceIdentifier)
    }

    @Test func everySourceIsListedAmongTheProviderServiceNames() {
        let listedSources = Set(Self.providerServiceNames.map(\.serviceIdentifier))

        #expect(listedSources == Set(LyricsProviders.ServiceID.allCases))
    }

    @Test func anUnknownServiceNameNamesNoSource() {
        #expect(LyricsProviders.ServiceID(serviceName: "Xiami") == nil)
        #expect(LyricsProviders.ServiceID(serviceName: "qq") == nil)
    }
}
