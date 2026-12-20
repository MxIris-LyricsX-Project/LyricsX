import Combine
import Dependencies
import Foundation
import LyricsAppCore
import LyricsFoundation
@testable import LyricsSettings
import Testing

@Suite("LyricsProviderCoordinator")
struct LyricsProviderCoordinatorTests {
    @Test("disabling sources filters them out of enabled token-free services")
    func enabledTokenFreeServicesRespectsSwitches() {
        let switches = LyricsSourceSwitches(disabledSourceIdentifiers: [
            LyricsProviders.Service.netease.id.rawValue,
            LyricsProviders.Service.musixmatch.id.rawValue,
        ])
        let enabled = LyricsProviderCoordinator.enabledTokenFreeServiceIdentifiers(using: switches)
        #expect(enabled == [.qq, .kugou, .lrclib])
    }

    @Test("reloadProviders builds only the token-free providers enabled by source switches")
    @MainActor
    func reloadProvidersFiltersActiveProviderGroup() async throws {
        var snapshot = SettingsSnapshot()
        snapshot.lyricsSources.disabledLyricsSources = [
            LyricsProviders.Service.netease.id.rawValue,
            LyricsProviders.Service.musixmatch.id.rawValue,
        ]
        try await withDependencies {
            $0.settingsSnapshot = SettingsSnapshotReader(snapshot)
        } operation: {
            let coordinator = LyricsProviderCoordinator(
                tokenReader: { _ in nil },
                appleMusicAuthorizationChecker: { _ in .denied },
                activePlayerName: { nil }
            )
            await coordinator.reloadProviders()
            let providerGroup = try #require(coordinator.lyricsManager as? LyricsProviders.Group)
            #expect(providerGroup.providers.count == 3)
        }
    }

    @Test("startObserving rebuilds provider group when disabledLyricsSources changes")
    @MainActor
    func startObservingRebuildsOnSourceSwitchChange() async throws {
        let settings = SettingsAccess.preview
        try await withDependencies {
            $0.settingsSnapshot = settings.snapshot
        } operation: {
            let coordinator = LyricsProviderCoordinator(
                tokenReader: { _ in nil },
                appleMusicAuthorizationChecker: { _ in .denied },
                activePlayerName: { nil }
            )
            coordinator.startObserving(playerTrackChanges: Empty().eraseToAnyPublisher())
            await coordinator.reloadProviders()
            let initialGroup = try #require(coordinator.lyricsManager as? LyricsProviders.Group)
            #expect(initialGroup.providers.count == 5)

            settings.lyricsSources.disabledLyricsSources = [
                LyricsProviders.Service.netease.id.rawValue,
                LyricsProviders.Service.kugou.id.rawValue,
            ]

            for _ in 0 ..< 50 {
                if let updatedGroup = coordinator.lyricsManager as? LyricsProviders.Group,
                   updatedGroup.providers.count == 3 {
                    break
                }
                try await Task.sleep(for: .milliseconds(10))
            }
            let updatedGroup = try #require(coordinator.lyricsManager as? LyricsProviders.Group)
            #expect(updatedGroup.providers.count == 3)
        }
    }

    @Test("reloadProviders reports noToken when Apple Music token is absent")
    @MainActor
    func reloadWithoutAppleMusicTokenSetsNoToken() async {
        let snapshot = SettingsSnapshot()
        await withDependencies {
            $0.settingsSnapshot = SettingsSnapshotReader(snapshot)
        } operation: {
            var appleMusicJoined = false
            let coordinator = LyricsProviderCoordinator(
                tokenReader: { _ in nil },
                appleMusicAuthorizationChecker: { _ in
                    Issue.record("authorizationChecker should not run without a token")
                    return .denied
                },
                activePlayerName: { nil },
                onAppleMusicSourceJoined: { appleMusicJoined = true }
            )
            await coordinator.reloadProviders()
            #expect(coordinator.appleMusicTokenCheck == .noToken)
            #expect(!appleMusicJoined)
        }
    }

    @Test("authorized Apple Music token joins provider group when switch is enabled")
    @MainActor
    func authorizedTokenJoinsWhenEnabled() async {
        let snapshot = SettingsSnapshot()
        await withDependencies {
            $0.settingsSnapshot = SettingsSnapshotReader(snapshot)
        } operation: {
            var joinCount = 0
            let coordinator = LyricsProviderCoordinator(
                tokenReader: { token in
                    token == .appleMusicMediaUser ? "valid-token" : nil
                },
                appleMusicAuthorizationChecker: { _ in
                    .authorized(storefront: "us")
                },
                activePlayerName: { nil },
                onAppleMusicSourceJoined: { joinCount += 1 }
            )
            await coordinator.reloadProviders()
            #expect(coordinator.appleMusicTokenCheck == .finished(.authorized(storefront: "us")))
            #expect(joinCount == 1)
        }
    }

    @Test("authorized Apple Music token still checks status but does not join when Apple Music source is disabled")
    @MainActor
    func authorizedTokenDoesNotJoinWhenDisabled() async {
        var snapshot = SettingsSnapshot()
        snapshot.lyricsSources.disabledLyricsSources = [LyricsProviders.Service.appleMusic.id.rawValue]
        await withDependencies {
            $0.settingsSnapshot = SettingsSnapshotReader(snapshot)
        } operation: {
            var joinCount = 0
            let coordinator = LyricsProviderCoordinator(
                tokenReader: { token in
                    token == .appleMusicMediaUser ? "valid-token" : nil
                },
                appleMusicAuthorizationChecker: { _ in
                    .authorized(storefront: "jp")
                },
                activePlayerName: { nil },
                onAppleMusicSourceJoined: { joinCount += 1 }
            )
            await coordinator.reloadProviders()
            #expect(coordinator.appleMusicTokenCheck == .finished(.authorized(storefront: "jp")))
            #expect(joinCount == 0)
        }
    }

    private actor SupersededReloadGate {
        private var checkCount = 0
        private var firstCheckContinuation: CheckedContinuation<LyricsProviders.AppleMusicAuthorizationStatus, Never>?

        func checkAuthorization() async -> LyricsProviders.AppleMusicAuthorizationStatus {
            checkCount += 1
            if checkCount == 1 {
                return await withCheckedContinuation { continuation in
                    firstCheckContinuation = continuation
                }
            }
            return .denied
        }

        func isHoldingFirstCheck() -> Bool {
            firstCheckContinuation != nil
        }

        func resumeFirstCheck(with status: LyricsProviders.AppleMusicAuthorizationStatus) {
            firstCheckContinuation?.resume(returning: status)
            firstCheckContinuation = nil
        }
    }

    @Test("superseded reload drops stale Apple Music verification result")
    @MainActor
    func supersededReloadIgnoresStaleVerdict() async {
        let snapshot = SettingsSnapshot()
        await withDependencies {
            $0.settingsSnapshot = SettingsSnapshotReader(snapshot)
        } operation: {
            let reloadGate = SupersededReloadGate()
            var joinCount = 0

            let coordinator = LyricsProviderCoordinator(
                tokenReader: { token in
                    token == .appleMusicMediaUser ? "token" : nil
                },
                appleMusicAuthorizationChecker: { _ in
                    await reloadGate.checkAuthorization()
                },
                activePlayerName: { nil },
                onAppleMusicSourceJoined: { joinCount += 1 }
            )

            let firstReload = Task { @MainActor in
                await coordinator.reloadProviders()
            }
            while await !reloadGate.isHoldingFirstCheck() {
                await Task.yield()
            }
            await coordinator.reloadProviders()
            #expect(coordinator.appleMusicTokenCheck == .finished(.denied))

            await reloadGate.resumeFirstCheck(with: .authorized(storefront: "us"))
            await firstReload.value

            #expect(coordinator.appleMusicTokenCheck == .finished(.denied))
            #expect(joinCount == 0)
        }
    }
}
