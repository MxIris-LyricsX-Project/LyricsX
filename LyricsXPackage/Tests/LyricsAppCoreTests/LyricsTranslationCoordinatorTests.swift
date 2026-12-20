import Dependencies
import Foundation
import LyricsAppCore
import LyricsFoundation
import LyricsSettings
import Testing

@Suite("LyricsTranslationCoordinator")
struct LyricsTranslationCoordinatorTests {
    @Test("resolvedTranslationRequest returns nil when translation engine is off")
    func offEngineReturnsNilRequest() throws {
        var snapshot = SettingsSnapshot()
        snapshot.translation.lyricsTranslationEngine = LyricsTranslationEngine.off.rawValue
        try withDependencies {
            $0.settingsSnapshot = SettingsSnapshotReader(snapshot)
        } operation: {
            let coordinator = LyricsTranslationCoordinator(
                currentTrack: { nil },
                currentLyrics: { nil },
                applyTranslatedLyrics: { _ in }
            )
            let request = try coordinator.resolvedTranslationRequest()
            #expect(request == nil)
        }
    }

    @Test("automatic search lifecycle defers AI translation until priority window closes or search ends")
    @MainActor
    func replacementWindowDefersUntilWindowClosesOrEnds() {
        let snapshot = SettingsSnapshot()
        withDependencies {
            $0.settingsSnapshot = SettingsSnapshotReader(snapshot)
        } operation: {
            let coordinator = LyricsTranslationCoordinator(
                currentTrack: { nil },
                currentLyrics: { nil },
                applyTranslatedLyrics: { _ in }
            )
            let searchIdentifier = UUID()
            let baseDate = Date(timeIntervalSince1970: 1_700_000_000)
            let closingDate = baseDate.addingTimeInterval(3)

            coordinator.noteSearchStarted(identifier: searchIdentifier, isAutomatic: true)
            #expect(coordinator.replacementWindowDecision(at: baseDate) == .afterTheSearchShowsAResult)

            coordinator.noteAutomaticSearchShowedFirstResult(identifier: searchIdentifier, closingAt: closingDate)
            #expect(coordinator.replacementWindowDecision(at: baseDate.addingTimeInterval(1)) == .at(closingDate))
            #expect(coordinator.replacementWindowDecision(at: closingDate) == .now)

            coordinator.noteAutomaticSearchEnded(identifier: searchIdentifier)
            #expect(coordinator.replacementWindowDecision(at: baseDate.addingTimeInterval(1)) == .now)
        }
    }
}
