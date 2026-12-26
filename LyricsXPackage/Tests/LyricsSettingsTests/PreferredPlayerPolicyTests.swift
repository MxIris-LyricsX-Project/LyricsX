import Testing
import LyricsSettings

// The General page's preferred player turns other options off: Automatic has
// no single player to launch and quit with, and Spotify, Audirvana and
// Swinsian do not say which file is playing, so lyrics beside the track can be
// neither loaded nor written back. The old pane forgot Swinsian when it
// opened (it disabled the option only once Swinsian was clicked).

private let automaticPlayerIndex = -1
private let musicPlayerIndex = 0
private let spotifyPlayerIndex = 1
private let voxPlayerIndex = 2
private let audirvanaPlayerIndex = 3
private let swinsianPlayerIndex = 4

private func generalSettingsWithEverythingOn() -> Settings.General {
    var general = Settings.General()
    general.preferredPlayerIndex = musicPlayerIndex
    general.launchAndQuitWithPlayer = true
    general.loadLyricsBesideTrack = true
    general.writeBackToLyricsBesideTrack = true
    general.writeBackOffsetsToEmbeddedLyrics = true
    return general
}

@Test
func autoPlayerClearsLaunchAndQuit() {
    var general = generalSettingsWithEverythingOn()

    PreferredPlayerPolicy.choosePlayer(atIndex: automaticPlayerIndex, in: &general)

    #expect(general.preferredPlayerIndex == automaticPlayerIndex)
    #expect(general.launchAndQuitWithPlayer == false)
    // Automatic follows Music among others, which does say which file plays.
    #expect(general.loadLyricsBesideTrack)
    #expect(general.writeBackToLyricsBesideTrack)
    #expect(general.writeBackOffsetsToEmbeddedLyrics)
    #expect(PreferredPlayerPolicy.adjustments(forPlayerIndex: automaticPlayerIndex) == PreferredPlayerAdjustments(
        disablesLaunchAndQuitWithPlayer: true,
        disablesLyricsBesideTrack: false
    ))
}

@Test(arguments: [spotifyPlayerIndex, audirvanaPlayerIndex, swinsianPlayerIndex])
func playersWithoutTrackFilesClearBesideTrackOptions(playerIndex: Int) {
    var general = generalSettingsWithEverythingOn()

    PreferredPlayerPolicy.choosePlayer(atIndex: playerIndex, in: &general)

    #expect(general.preferredPlayerIndex == playerIndex)
    #expect(general.loadLyricsBesideTrack == false)
    #expect(general.writeBackToLyricsBesideTrack == false)
    #expect(general.writeBackOffsetsToEmbeddedLyrics == false)
    #expect(general.launchAndQuitWithPlayer)
    #expect(PreferredPlayerPolicy.adjustments(forPlayerIndex: playerIndex) == PreferredPlayerAdjustments(
        disablesLaunchAndQuitWithPlayer: false,
        disablesLyricsBesideTrack: true
    ))
}

@Test(arguments: [musicPlayerIndex, voxPlayerIndex])
func playersWithTrackFilesClearNothing(playerIndex: Int) {
    var general = generalSettingsWithEverythingOn()
    general.preferredPlayerIndex = automaticPlayerIndex

    PreferredPlayerPolicy.choosePlayer(atIndex: playerIndex, in: &general)

    var expected = generalSettingsWithEverythingOn()
    expected.preferredPlayerIndex = playerIndex
    #expect(general == expected)
    #expect(PreferredPlayerPolicy.adjustments(forPlayerIndex: playerIndex) == PreferredPlayerAdjustments(
        disablesLaunchAndQuitWithPlayer: false,
        disablesLyricsBesideTrack: false
    ))
}

/// An index no player has (a newer build's player, say) follows no single
/// player, as Automatic does, so the old pane showed it as Automatic.
@Test(arguments: [-2, 5, 99])
func anIndexWithoutAPlayerDisablesLaunchAndQuit(playerIndex: Int) {
    #expect(PreferredPlayerPolicy.adjustments(forPlayerIndex: playerIndex).disablesLaunchAndQuitWithPlayer)
}
