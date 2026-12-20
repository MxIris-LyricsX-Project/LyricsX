import AppKit
@_exported import Dependencies
import Foundation
import MusicPlayer

/// Process-wide bootstrap storage configured once by the app shell at launch.
///
/// Unit tests can override `DependencyValues.lyricsAppConfiguration` and
/// `DependencyValues.lyricsAppEnvironment` via `withDependencies` without
/// mutating global state.
public enum LyricsAppRuntime {
    private static let lock = NSLock()
    private static var storedConfiguration: LyricsAppConfiguration = .defaultConfiguration()
    private static var storedEnvironment = LyricsAppEnvironment()
    private static var cachedGroupDefaults: UserDefaults?
    private static var cachedSharedDefaults: UserDefaults?
    private static var resolvedLiveConfiguration: LyricsAppConfiguration?

    /// Configures host identifiers and shell-injected closures before any
    /// `LyricsAppCore` coordinator starts.
    public static func configure(
        configuration: LyricsAppConfiguration,
        environment: LyricsAppEnvironment
    ) {
        lock.lock()
        let priorLiveConfiguration = resolvedLiveConfiguration
        storedConfiguration = configuration
        storedEnvironment = environment
        cachedGroupDefaults = UserDefaults(suiteName: configuration.groupIdentifier)
        cachedSharedDefaults = UserDefaults(suiteName: configuration.sharedSuiteName)
        lock.unlock()

        if let priorLiveConfiguration, priorLiveConfiguration != configuration {
            assertionFailure(
                "LyricsAppRuntime.configure(...) received \(configuration.bundleIdentifier) after @Dependency(\\.lyricsAppConfiguration) already cached \(priorLiveConfiguration.bundleIdentifier)."
            )
        }
    }

    /// Dynamic forwarding wrapper used as `DependencyValues.lyricsAppEnvironment`'s
    /// live value so closures registered by `configure(...)` take effect even if
    /// `swift-dependencies` cached the live value before launch configuration ran.
    public static var liveEnvironment: LyricsAppEnvironment {
        LyricsAppEnvironment(
            convertChineseText: { environment.convertChineseText($0) },
            terminateApplication: { environment.terminateApplication() }
        )
    }

    fileprivate static func resolveLiveConfiguration() -> LyricsAppConfiguration {
        lock.lock()
        defer { lock.unlock() }
        resolvedLiveConfiguration = storedConfiguration
        return storedConfiguration
    }

    public static var configuration: LyricsAppConfiguration {
        lock.lock()
        defer { lock.unlock() }
        return storedConfiguration
    }

    public static var environment: LyricsAppEnvironment {
        lock.lock()
        defer { lock.unlock() }
        return storedEnvironment
    }

    public static var groupDefaults: UserDefaults {
        lock.lock()
        defer { lock.unlock() }
        if let cachedGroupDefaults {
            return cachedGroupDefaults
        }
        let defaults = UserDefaults(suiteName: storedConfiguration.groupIdentifier)!
        cachedGroupDefaults = defaults
        return defaults
    }

    public static var sharedDefaults: UserDefaults {
        lock.lock()
        defer { lock.unlock() }
        if let cachedSharedDefaults {
            return cachedSharedDefaults
        }
        let defaults = UserDefaults(suiteName: storedConfiguration.sharedSuiteName)!
        cachedSharedDefaults = defaults
        return defaults
    }
}

private enum LyricsAppConfigurationDependencyKey: DependencyKey {
    static var liveValue: LyricsAppConfiguration {
        LyricsAppRuntime.resolveLiveConfiguration()
    }

    static var testValue: LyricsAppConfiguration {
        .development
    }
}

private enum LyricsAppEnvironmentDependencyKey: DependencyKey {
    static var liveValue: LyricsAppEnvironment {
        LyricsAppRuntime.liveEnvironment
    }

    static var testValue: LyricsAppEnvironment {
        LyricsAppEnvironment()
    }
}

private enum PlaybackRouteOffsetsDependencyKey: DependencyKey {
    static var liveValue: PlaybackRouteLyricsOffsetController {
        PlaybackRouteLyricsOffsetController.shared
    }

    static var testValue: PlaybackRouteLyricsOffsetController {
        PlaybackRouteLyricsOffsetController.fixed(offset: 0)
    }
}

private enum ArtworkSimilarityScorerDependencyKey: DependencyKey {
    static var liveValue: ArtworkSimilarityScorer {
        ArtworkSimilarityScorer.shared
    }

    static var testValue: ArtworkSimilarityScorer {
        ArtworkSimilarityScorer()
    }
}

private enum HighResolutionArtworkDependencyKey: DependencyKey {
    static var liveValue: HighResolutionArtworkService {
        HighResolutionArtworkService.shared
    }
}

private enum LyricsPlaybackDependencyKey: DependencyKey {
    static var liveValue: LyricsPlaybackCoordinator {
        LyricsPlaybackCoordinator.shared
    }
}

private enum LyricsProvidersDependencyKey: DependencyKey {
    static var liveValue: LyricsProviderCoordinator {
        LyricsPlaybackCoordinator.shared.providers
    }
}

public extension DependencyValues {
    var lyricsPlayback: LyricsPlaybackCoordinator {
        get { self[LyricsPlaybackDependencyKey.self] }
        set { self[LyricsPlaybackDependencyKey.self] = newValue }
    }

    var lyricsProviders: LyricsProviderCoordinator {
        get { self[LyricsProvidersDependencyKey.self] }
        set { self[LyricsProvidersDependencyKey.self] = newValue }
    }

    var lyricsAppConfiguration: LyricsAppConfiguration {
        get { self[LyricsAppConfigurationDependencyKey.self] }
        set { self[LyricsAppConfigurationDependencyKey.self] = newValue }
    }

    var lyricsAppEnvironment: LyricsAppEnvironment {
        get { self[LyricsAppEnvironmentDependencyKey.self] }
        set { self[LyricsAppEnvironmentDependencyKey.self] = newValue }
    }

    var playbackRouteOffsets: PlaybackRouteLyricsOffsetController {
        get { self[PlaybackRouteOffsetsDependencyKey.self] }
        set { self[PlaybackRouteOffsetsDependencyKey.self] = newValue }
    }

    var artworkSimilarityScorer: ArtworkSimilarityScorer {
        get { self[ArtworkSimilarityScorerDependencyKey.self] }
        set { self[ArtworkSimilarityScorerDependencyKey.self] = newValue }
    }

    var highResolutionArtwork: HighResolutionArtworkService {
        get { self[HighResolutionArtworkDependencyKey.self] }
        set { self[HighResolutionArtworkDependencyKey.self] = newValue }
    }
}

// MARK: - Shared Process Handles

// 7 days. After this period of time since the app built, the app is not considered as "in review".
public let masReviewPeriodLimit: TimeInterval = 60 * 60 * 24 * 7

public var lyricsXGroupIdentifier: String { LyricsAppRuntime.configuration.groupIdentifier }
public var lyricsXSharedSuiteName: String { LyricsAppRuntime.configuration.sharedSuiteName }
public var lyricsXHelperIdentifier: String { LyricsAppRuntime.configuration.helperIdentifier }
public var lyricsXErrorDomain: String { LyricsAppRuntime.configuration.errorDomain }

public let defaults = UserDefaults.standard

// Two distinct shared channels, deliberately kept separate:
//
// 1. `sharedDefaults` — shared between the app and the (non-sandboxed)
//    LyricsXHelper via a plain preferences suite at
//    ~/Library/Preferences/<suite>.plist.
//
// 2. `lyricsXGroupIdentifier` — the App Group container shared with the
//    sandboxed LyricsXWidget extension (via WidgetDataStore).
public var groupDefaults: UserDefaults { LyricsAppRuntime.groupDefaults }
public var sharedDefaults: UserDefaults { LyricsAppRuntime.sharedDefaults }
public let defaultNC = NotificationCenter.default
public let workspaceNC = NSWorkspace.shared.notificationCenter
public var selectedPlayer: MusicPlayers.Selected { MusicPlayers.Selected.shared }

public let isInSandbox = ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] != nil
public let isFromMacAppStore = (try? Bundle.main.appStoreReceiptURL?.checkResourceIsReachable()) == true
