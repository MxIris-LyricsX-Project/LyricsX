import Dependencies
import Foundation
import LyricsAppCore
import LyricsFoundation
import LyricsSettings
import LyricsUtilities
import Testing

@Suite("LyricsTranslationCoordinator")
struct LyricsTranslationCoordinatorTests {
    private func makeIsolatedDefaults() throws -> (UserDefaults, String) {
        let suiteName = "LyricsTranslationCoordinatorTests.\(UUID().uuidString)"
        let userDefaults = try #require(UserDefaults(suiteName: suiteName))
        userDefaults.removePersistentDomain(forName: suiteName)
        return (userDefaults, suiteName)
    }

    @Test("resolvedTranslationRequest returns nil when translation engine is off")
    func offEngineReturnsNilRequest() throws {
        let (isolatedDefaults, suiteName) = try makeIsolatedDefaults()
        defer { isolatedDefaults.removePersistentDomain(forName: suiteName) }

        var snapshot = SettingsSnapshot()
        snapshot.translation.lyricsTranslationEngine = LyricsTranslationEngine.off.rawValue
        try withDependencies {
            $0.settingsSnapshot = SettingsSnapshotReader(snapshot)
        } operation: {
            let coordinator = LyricsTranslationCoordinator(
                userDefaults: isolatedDefaults,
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
    func replacementWindowDefersUntilWindowClosesOrEnds() throws {
        let (isolatedDefaults, suiteName) = try makeIsolatedDefaults()
        defer { isolatedDefaults.removePersistentDomain(forName: suiteName) }

        let snapshot = SettingsSnapshot()
        withDependencies {
            $0.settingsSnapshot = SettingsSnapshotReader(snapshot)
        } operation: {
            let coordinator = LyricsTranslationCoordinator(
                userDefaults: isolatedDefaults,
                currentTrack: { nil },
                currentLyrics: { nil },
                applyTranslatedLyrics: { _ in }
            )
            let searchIdentifier = UUID()
            let baseDate = Date(timeIntervalSince1970: 1_700_000_000)
            let closingDate = baseDate.addingTimeInterval(3)

            let decisionBeforeFirstResult = performOnLyricsDisplayQueue {
                coordinator.noteSearchStarted(identifier: searchIdentifier, isAutomatic: true)
                return coordinator.replacementWindowDecision(at: baseDate)
            }
            #expect(decisionBeforeFirstResult == .afterTheSearchShowsAResult)

            coordinator.noteAutomaticSearchShowedFirstResult(identifier: searchIdentifier, closingAt: closingDate)
            let (decisionInsideWindow, decisionAtClose) = performOnLyricsDisplayQueue {
                (
                    coordinator.replacementWindowDecision(at: baseDate.addingTimeInterval(1)),
                    coordinator.replacementWindowDecision(at: closingDate)
                )
            }
            #expect(decisionInsideWindow == .at(closingDate))
            #expect(decisionAtClose == .now)

            coordinator.noteAutomaticSearchEnded(identifier: searchIdentifier)
            let decisionAfterSearchEnded = performOnLyricsDisplayQueue {
                coordinator.replacementWindowDecision(at: baseDate.addingTimeInterval(1))
            }
            #expect(decisionAfterSearchEnded == .now)
        }
    }
}
