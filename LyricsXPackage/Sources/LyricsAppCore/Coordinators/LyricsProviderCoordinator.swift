import Combine
import Foundation
import LyricsFoundation
import LyricsSettings
import LyricsUtilities
import MusicPlayer

/// Builds and refreshes the active `LyricsProviders.Group` from user source
/// switches, tokens, and Apple Music name-recovery settings, publishing the
/// Apple Music `media-user-token` verification state for the Settings window.
public final class LyricsProviderCoordinator {
    @Dependency(\.settingsSnapshot) private var settingsSnapshot

    public private(set) var lyricsManager: LyricsProvider

    /// Where the check of the Apple Music `media-user-token` stands, for the
    /// Apple Music settings page. Set on the main actor by `reloadProviders()`.
    @Published public private(set) var appleMusicTokenCheck: AppleMusicTokenCheck = .noToken

    /// Counts `reloadProviders()` calls so a token check returning after a
    /// newer reload started is dropped. Main actor only.
    private var reloadGeneration = 0

    private let tokenReader: @Sendable (LyricsSourceToken) -> String?
    private let appleMusicAuthorizationChecker: @Sendable (LyricsProviders.AppleMusicOptions) async -> LyricsProviders.AppleMusicAuthorizationStatus
    private let activePlayerName: () -> MusicPlayerName?
    public var onAppleMusicSourceJoined: (() -> Void)?

    private var observations = Set<AnyCancellable>()

    public init(
        tokenReader: @escaping @Sendable (LyricsSourceToken) -> String? = { LyricsSourceTokenStore.token($0) },
        appleMusicAuthorizationChecker: @escaping @Sendable (LyricsProviders.AppleMusicOptions) async -> LyricsProviders.AppleMusicAuthorizationStatus = { options in
            await LyricsProviders.Service.appleMusic.authorizationStatus(for: options)
        },
        activePlayerName: @escaping () -> MusicPlayerName? = { selectedPlayer.name },
        onAppleMusicSourceJoined: (() -> Void)? = nil
    ) {
        self.lyricsManager = LyricsProviders.Group()
        self.tokenReader = tokenReader
        self.appleMusicAuthorizationChecker = appleMusicAuthorizationChecker
        self.activePlayerName = activePlayerName
        self.onAppleMusicSourceJoined = onAppleMusicSourceJoined
    }

    /// Subscribes to settings and player changes that require rebuilding the
    /// provider group.
    public func startObserving(
        playerTrackChanges: AnyPublisher<Void, Never>
    ) {
        // Rebuild the provider group when something that gates the Apple Music
        // name-recovery plugin changes. The plugin is mounted only when the
        // user toggle is on AND the active player is Apple Music.
        Publishers.MergeMany(
            settingsSnapshot.changes(of: \.lyricsSources.appleMusicNameRecoveryEnabled),
            settingsSnapshot.changes(of: \.general.preferredPlayerIndex, \.lab.useSystemWideNowPlaying, \.lab.systemWideNowPlayingAppList),
            playerTrackChanges
        )
        .receive(on: DispatchQueue.main)
        .map { [settingsSnapshot, activePlayerName] in
            (settingsSnapshot.current.lyricsSources.appleMusicNameRecoveryEnabled, activePlayerName())
        }
        .removeDuplicates(by: ==)
        .sink { [weak self] _ in
            Task { @MainActor in await self?.reloadProviders() }
        }
        .store(in: &observations)

        // A source switched off on the Lyrics Sources settings page is never
        // created, so switching one rebuilds the manager. It takes effect from
        // the next search; lyrics on screen stay.
        settingsSnapshot.lyricsSourceSwitchChanges
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in
                Task { @MainActor in await self?.reloadProviders() }
            }
            .store(in: &observations)
    }

    /// Computes which token-free service identifiers are enabled for the given switch state.
    public static func enabledTokenFreeServiceIdentifiers(
        using sourceSwitches: LyricsSourceSwitches
    ) -> [LyricsProviders.ServiceID] {
        var serviceIdentifiers: [LyricsProviders.ServiceID] = [
            LyricsProviders.Service.netease.id,
            LyricsProviders.Service.qq.id,
            LyricsProviders.Service.kugou.id,
            LyricsProviders.Service.lrclib.id,
        ].filter { sourceSwitches.isEnabled($0) }
        if sourceSwitches.isEnabled(.musixmatch) {
            serviceIdentifiers.append(.musixmatch)
        }
        return serviceIdentifiers
    }

    /// Installs the sources that need no token, which takes no waiting: a
    /// search that starts from here on has them. Returns them with the search
    /// plugins, for `reloadProviders()` to add Apple Music to.
    ///
    /// Playback calls this before it follows the player. A search asks the
    /// sources there are when it starts, and the song playing at launch is
    /// searched for at once.
    @MainActor
    @discardableResult
    public func installTokenFreeProviders() -> (providers: [LyricsProvider], plugins: [LyricsSearchRequestPlugin]) {
        // A source the user switched off on the Lyrics Sources page is never created,
        // so no search — automatic, the search panel's or the next-candidate
        // refill — sends it a request.
        let sourceSwitches = LyricsSourceSwitches(
            disabledSourceIdentifiers: settingsSnapshot.current.lyricsSources.disabledLyricsSources
        )
        let musixmatchToken = tokenReader(.musixmatch)
        let tokenFreeProviders: [LyricsProvider] = Self.enabledTokenFreeServiceIdentifiers(using: sourceSwitches)
            .compactMap { serviceIdentifier in
                switch serviceIdentifier {
                case .netease:
                    return LyricsProviders.Service.netease.create()
                case .qq:
                    return LyricsProviders.Service.qq.create()
                case .kugou:
                    return LyricsProviders.Service.kugou.create()
                case .lrclib:
                    return LyricsProviders.Service.lrclib.create()
                case .musixmatch:
                    return LyricsProviders.Service.musixmatch.create(.init(usertoken: musixmatchToken))
                case .appleMusic:
                    return nil
                }
            }

        // Route B: for Apple Music tracks, a search plugin recovers the
        // native-script name via the Apple Music catalog so the providers
        // can match it.
        var plugins: [LyricsSearchRequestPlugin] = []
        if #available(macOS 12.0, *),
           settingsSnapshot.current.lyricsSources.appleMusicNameRecoveryEnabled,
           activePlayerName() == .appleMusic {
            plugins.append(AppleMusicNameRecoveryPlugin())
        }

        lyricsManager = LyricsProviders.Group(providers: tokenFreeProviders, plugins: plugins)
        return (tokenFreeProviders, plugins)
    }

    @MainActor
    public func reloadProviders() async {
        reloadGeneration += 1
        let generation = reloadGeneration

        // Installed before the token check below, which waits on the network:
        // a search that starts meanwhile still has every source that needs no token.
        let (tokenFreeProviders, plugins) = installTokenFreeProviders()

        // Route A: official Apple Music syllable-lyrics via amp-api. Only
        // added once amp-api has accepted the user's `media-user-token`.
        guard #available(macOS 12.0, *),
              let token = tokenReader(.appleMusicMediaUser)
        else {
            appleMusicTokenCheck = .noToken
            return
        }
        appleMusicTokenCheck = .checking
        let options = LyricsProviders.AppleMusicOptions(
            mediaUserToken: token,
            storefrontOverride: settingsSnapshot.current.lyricsSources.appleMusicStorefront.flatMap { $0.isEmpty ? nil : $0 },
            languageOverride: settingsSnapshot.current.lyricsSources.appleMusicLanguage.flatMap { $0.isEmpty ? nil : $0 }
        )
        let status = await appleMusicAuthorizationChecker(options)
        // A newer call has installed its own sources and started its own
        // check while this one waited; this verdict is about settings that
        // may no longer hold.
        guard generation == reloadGeneration else { return }

        appleMusicTokenCheck = .finished(status)
        let sourceSwitches = LyricsSourceSwitches(
            disabledSourceIdentifiers: settingsSnapshot.current.lyricsSources.disabledLyricsSources
        )
        // The check above runs even with Apple Music switched off: its verdict
        // is what the Apple Music page shows under the token field.
        if appleMusicTokenCheck.includesAppleMusicLyrics, sourceSwitches.isEnabled(.appleMusic) {
            lyricsManager = LyricsProviders.Group(
                providers: tokenFreeProviders + [LyricsProviders.Service.appleMusic.create(options)],
                plugins: plugins
            )
            onAppleMusicSourceJoined?()
        }
    }
}
