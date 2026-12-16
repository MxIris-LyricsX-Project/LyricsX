import Testing
import LyricsXSettings

// The Filter page saves its keyword list on every edit, so a row the user has
// just added and not filled in yet, or a keyword typed with a stray space, is
// what the page hands over. A blank keyword would match every line — in
// `LyricsX/Utility/Extension.swift` a plain keyword is a "contains" test — and
// filter the whole lyrics away.

@Test
func filterKeywordsDropEmptyLinesAndKeepOrder() {
    let keywords = ["作词", "", "/\\d{8}", "   ", "\n", "作曲"]

    #expect(FilterKeywordPolicy.normalized(keywords) == ["作词", "/\\d{8}", "作曲"])
}

@Test
func filterKeywordsAreTrimmed() {
    #expect(FilterKeywordPolicy.normalized([" 作词 ", "\t/^\\.$\n"]) == ["作词", "/^\\.$"])
}

/// Whatever the user typed twice stays twice: dropping a duplicate would make
/// a row vanish under the user's cursor.
@Test
func filterKeywordsKeepDuplicates() {
    #expect(FilterKeywordPolicy.normalized(["作词", "作曲", "作词"]) == ["作词", "作曲", "作词"])
}

@Test
func theDefaultKeywordsAreAlreadyNormalized() {
    let defaultKeywords = Settings.Filter.default.lyricsFilterKeys

    #expect(FilterKeywordPolicy.normalized(defaultKeywords) == defaultKeywords)
}
