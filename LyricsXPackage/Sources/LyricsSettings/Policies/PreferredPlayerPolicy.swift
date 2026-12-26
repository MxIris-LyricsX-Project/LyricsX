/// What choosing a preferred player turns off on the General page.
public struct PreferredPlayerAdjustments: Equatable, Sendable {
    /// Launching and quitting with the player needs one player to follow.
    public var disablesLaunchAndQuitWithPlayer: Bool
    /// Loading lyrics from beside the track, and writing them back there, need
    /// a player that tells which file is playing.
    public var disablesLyricsBesideTrack: Bool

    public init(disablesLaunchAndQuitWithPlayer: Bool, disablesLyricsBesideTrack: Bool) {
        self.disablesLaunchAndQuitWithPlayer = disablesLaunchAndQuitWithPlayer
        self.disablesLyricsBesideTrack = disablesLyricsBesideTrack
    }
}

/// How the preferred player (`Settings.General.preferredPlayerIndex`) limits
/// the General page's other options.
///
/// The indices are the app's `MusicPlayerName(index:)`: 0 Music, 1 Spotify,
/// 2 Vox, 3 Audirvana, 4 Swinsian, and -1 for Automatic.
public enum PreferredPlayerPolicy {
    public static let automaticPlayerIndex = -1

    /// The players that say which file is playing: Music and Vox.
    private static let playerIndicesWithTrackFiles: Set<Int> = [0, 2]

    /// Every index a player has; any other index, Automatic included, follows
    /// no single player.
    private static let playerIndices = 0 ... 4

    /// What `playerIndex` disables: Automatic (and an index no player has)
    /// disables launching and quitting with the player; Spotify, Audirvana and
    /// Swinsian disable loading and writing back lyrics beside the track.
    public static func adjustments(forPlayerIndex playerIndex: Int) -> PreferredPlayerAdjustments {
        let hasPlayer = playerIndices.contains(playerIndex)
        return PreferredPlayerAdjustments(
            disablesLaunchAndQuitWithPlayer: !hasPlayer,
            disablesLyricsBesideTrack: hasPlayer && !playerIndicesWithTrackFiles.contains(playerIndex)
        )
    }

    /// Makes `playerIndex` the preferred player and clears what it disables.
    /// What it leaves enabled keeps its value.
    public static func choosePlayer(atIndex playerIndex: Int, in general: inout Settings.General) {
        general.preferredPlayerIndex = playerIndex
        let adjustments = adjustments(forPlayerIndex: playerIndex)
        if adjustments.disablesLaunchAndQuitWithPlayer {
            general.launchAndQuitWithPlayer = false
        }
        if adjustments.disablesLyricsBesideTrack {
            general.loadLyricsBesideTrack = false
            general.writeBackToLyricsBesideTrack = false
            general.writeBackOffsetsToEmbeddedLyrics = false
        }
    }
}

extension Settings.General {
    /// The preferred player as the General page's player picker edits it:
    /// setting it goes through ``PreferredPlayerPolicy/choosePlayer(atIndex:in:)``,
    /// so what the player turns off is cleared in the same write, and no
    /// subscriber sees the new player with the old options.
    ///
    /// A computed property rather than stored: the model keeps only
    /// `preferredPlayerIndex`.
    public var preferredPlayerChoice: Int {
        get { preferredPlayerIndex }
        set { PreferredPlayerPolicy.choosePlayer(atIndex: newValue, in: &self) }
    }
}
