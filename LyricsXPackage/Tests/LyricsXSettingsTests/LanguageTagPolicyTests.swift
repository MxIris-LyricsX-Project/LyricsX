import Testing
import LyricsXFoundation
import LyricsXSettings

// The Translation page's two language fields take a language tag such as
// zh-Hans or ja. Blank means "the default" (each field says which), a tag is
// stored in its normalized spelling, and anything else is refused, keeping
// the stored value.

@Test(arguments: ["a", "1a", "toolonglanguage", "zh--Hans", "zh-", "zh Hans", "中文", "zh-Hans!", "zh-toolongsubtag"])
func invalidLanguageTagsAreRejected(text: String) {
    #expect(LanguageTagPolicy.entry(for: text) == .invalid)
    #expect(LanguageTagPolicy.normalizedLanguageTag(text) == nil)
}

@Test(arguments: [
    ("ja", "ja"),
    (" ja\n", "ja"),
    ("ZH_hans", "zh-Hans"),
    ("zh-hant-tw", "zh-Hant-TW"),
    ("en-us", "en-US"),
    ("es-419", "es-419"),
])
func validLanguageTagsAreNormalized(text: String, languageTag: String) {
    #expect(LanguageTagPolicy.entry(for: text) == .languageTag(languageTag))
    #expect(LanguageTagPolicy.normalizedLanguageTag(text) == languageTag)
}

@Test(arguments: ["", "  ", "\n\t"])
func blankTextIsNeitherATagNorRejected(text: String) {
    #expect(LanguageTagPolicy.entry(for: text) == .blank)
}

/// The settings module carries its own copy of the rule rather than depend on
/// `LyricsXFoundation`, whose translators read the stored tag back through
/// `AILyricsTranslationPolicy.normalizedLanguageIdentifier`. The page must
/// accept exactly what they accept and store it as they spell it.
@Test(arguments: [
    "", " ", "ja", "JA", "zh-Hans", "zh_hant", "zh-Hant-TW", "en-us", "es-419", "sr-Latn-RS", "de-CH-1996",
    "a", "1a", "toolonglanguage", "zh--Hans", "zh-", "-zh", "zh Hans", "中文", "zh-Hans!", "zh-toolongsubtag", "x-private",
])
func theLanguageTagRuleMatchesTheTranslators(text: String) {
    #expect(LanguageTagPolicy.normalizedLanguageTag(text) == AILyricsTranslationPolicy.normalizedLanguageIdentifier(text))
}
