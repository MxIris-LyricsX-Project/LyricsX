import Dependencies
import Foundation
@testable import LyricsAppCore
import LyricsFoundation
import Testing

@Suite("LyricsAppRuntime & Service Isolation", .serialized)
struct LyricsAppRuntimeAndServicesTests {
    @Test("defaultConfiguration selects development for dev bundle identifiers and production otherwise")
    func defaultConfigurationFollowsBundleIdentifier() {
        #expect(LyricsAppConfiguration.defaultConfiguration(forBundleIdentifier: "dev.JH.LyricsX") == .development)
        #expect(LyricsAppConfiguration.defaultConfiguration(forBundleIdentifier: "com.JH.LyricsX") == .production)
        #expect(LyricsAppConfiguration.defaultConfiguration(forBundleIdentifier: nil) == .production)
    }

    @Test("liveEnvironment forwards dynamically to closures registered later via configure")
    func liveEnvironmentForwardsAfterConfigure() {
        let originalConfiguration = LyricsAppRuntime.configuration
        let originalEnvironment = LyricsAppRuntime.environment
        defer {
            LyricsAppRuntime.configure(
                configuration: originalConfiguration,
                environment: originalEnvironment
            )
        }

        let forwardingEnvironment = LyricsAppRuntime.liveEnvironment
        LyricsAppRuntime.configure(
            configuration: originalConfiguration,
            environment: LyricsAppEnvironment(
                convertChineseText: { "converted:\($0)" },
                terminateApplication: {}
            )
        )
        #expect(forwardingEnvironment.convertChineseText("hello") == "converted:hello")
    }

    @Test("services read bundleIdentifier from injected lyricsAppConfiguration and support isolated artwork cache directory")
    func servicesRespectInjectedAppConfiguration() {
        let customConfiguration = LyricsAppConfiguration(
            bundleIdentifier: "test.custom.LyricsX",
            groupIdentifier: "test.group",
            sharedSuiteName: "test.suite",
            helperIdentifier: "test.helper",
            errorDomain: "test.custom.LyricsX"
        )
        let temporaryDirectoryURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("LyricsAppCoreTests-ArtworkCache-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: temporaryDirectoryURL) }

        withDependencies {
            $0.lyricsAppConfiguration = customConfiguration
        } operation: {
            #expect(AILyricsTranslationCredentialStore.service == "test.custom.LyricsX.ai-lyrics-translation")
            #expect(LyricsSourceTokenStore.service == "test.custom.LyricsX.lyrics-source-tokens")

            let isolatedArtworkService = HighResolutionArtworkService(cacheDirectoryURL: temporaryDirectoryURL)
            #expect(isolatedArtworkService.cacheDirectoryURL == temporaryDirectoryURL)
            #expect(FileManager.default.fileExists(atPath: temporaryDirectoryURL.path))
        }
    }

    @Test("LyricsSearchCoordinator resolves default artworkScorer from DependencyValues")
    func searchCoordinatorUsesInjectedArtworkScorer() {
        let isolatedScorer = ArtworkSimilarityScorer()
        withDependencies {
            $0.artworkSimilarityScorer = isolatedScorer
        } operation: {
            let coordinator = LyricsSearchCoordinator(
                providerGroup: { LyricsProviders.Group() },
                currentTrack: { nil },
                currentPlayerBundleIdentifier: { nil },
                currentLyrics: { nil },
                setCurrentLyrics: { _ in }
            )
            #expect(coordinator.artworkScorer === isolatedScorer)
            #expect(coordinator.artworkScorer !== ArtworkSimilarityScorer.shared)
        }
    }

    @Test("PlaybackRouteLyricsOffsetController.fixed isolates writes from UserDefaults.standard")
    func fixedPlaybackRouteOffsetsDoesNotMutateStandardUserDefaults() {
        let beforeData = UserDefaults.standard.data(forKey: "PlaybackRouteLyricsOffsets")
        let fixedController = PlaybackRouteLyricsOffsetController.fixed(offset: 0)
        let route = PlaybackRoute(
            playerBundleIdentifier: "com.example.IsolatedPlayer",
            outputDeviceIdentifier: "isolated-device"
        )
        fixedController.setOffset(350, for: route, playerName: "Isolated", outputDeviceName: "Device")
        #expect(fixedController.offsets.offset(for: route) == 350)
        #expect(UserDefaults.standard.data(forKey: "PlaybackRouteLyricsOffsets") == beforeData)
    }
}
