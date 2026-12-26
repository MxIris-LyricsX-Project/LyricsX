import Foundation
import Testing
@testable import LyricsTranslation

// The Translation settings page: the engine menu, "Configure…" for AI
// translation, and the "Download…" button beside the status. System
// Translation needs macOS 26; below it the engine is shown but cannot be
// picked, a stored choice of it reads as off, and nothing offers a download.

private let japaneseToSimplifiedChinese = SystemTranslationLanguagePair(sourceLanguage: "ja", targetLanguage: "zh-Hans")

@Test(arguments: [nil, "off", "system", "ai"] as [String?])
func systemTranslationIsDisabledBelowMacOS26(storedEngine: String?) {
    #expect(LyricsTranslationSettingsPolicy.isSelectable(.system, isSystemTranslationAvailable: false) == false)

    let controlStates = LyricsTranslationSettingsPolicy.controlStates(
        storedEngine: storedEngine,
        languagePairToDownload: japaneseToSimplifiedChinese,
        isSystemTranslationAvailable: false
    )

    #expect(controlStates.selectedEngine != .system)
    #expect(controlStates.languagePairToDownload == nil)
}

@Test
func aStoredSystemChoiceReadsAsOffBelowMacOS26() {
    let controlStates = LyricsTranslationSettingsPolicy.controlStates(
        storedEngine: "system",
        languagePairToDownload: nil,
        isSystemTranslationAvailable: false
    )

    #expect(controlStates.selectedEngine == .off)
}

@Test(arguments: LyricsTranslationEngine.allCases)
func fromMacOS26EveryEngineCanBePicked(engine: LyricsTranslationEngine) {
    #expect(LyricsTranslationSettingsPolicy.isSelectable(engine, isSystemTranslationAvailable: true))
}

@Test(arguments: [LyricsTranslationEngine.off, .ai])
func theOtherEnginesCanBePickedOnAnySystem(engine: LyricsTranslationEngine) {
    #expect(LyricsTranslationSettingsPolicy.isSelectable(engine, isSystemTranslationAvailable: false))
}

@Test(arguments: [
    ("off", false),
    ("system", false),
    ("ai", true),
])
func configureIsOnlyForAITranslation(storedEngine: String, isConfigureEnabled: Bool) {
    let controlStates = LyricsTranslationSettingsPolicy.controlStates(
        storedEngine: storedEngine,
        languagePairToDownload: nil,
        isSystemTranslationAvailable: true
    )

    #expect(controlStates.isConfigureEnabled == isConfigureEnabled)
}

/// AppController keeps the pair until other lyrics arrive, whichever engine
/// runs; the button is only for System Translation waiting on it.
@Test(arguments: [
    ("off", false),
    ("system", true),
    ("ai", false),
])
func theDownloadButtonShowsOnlyWhileSystemTranslationWaits(storedEngine: String, showsDownload: Bool) {
    let controlStates = LyricsTranslationSettingsPolicy.controlStates(
        storedEngine: storedEngine,
        languagePairToDownload: japaneseToSimplifiedChinese,
        isSystemTranslationAvailable: true
    )

    #expect(controlStates.languagePairToDownload == (showsDownload ? japaneseToSimplifiedChinese : nil))
}

@Test
func nothingToDownloadShowsNoButton() {
    let controlStates = LyricsTranslationSettingsPolicy.controlStates(
        storedEngine: "system",
        languagePairToDownload: nil,
        isSystemTranslationAvailable: true
    )

    #expect(controlStates.selectedEngine == .system)
    #expect(controlStates.languagePairToDownload == nil)
}

@Test
func theSystemTranslationGateFollowsTheSystemVersion() {
    let isMacOS26OrLater = ProcessInfo.processInfo.isOperatingSystemAtLeast(
        OperatingSystemVersion(majorVersion: 26, minorVersion: 0, patchVersion: 0)
    )

    #expect(LyricsTranslationSettingsPolicy.isSystemTranslationAvailableOnThisSystem == isMacOS26OrLater)
}
