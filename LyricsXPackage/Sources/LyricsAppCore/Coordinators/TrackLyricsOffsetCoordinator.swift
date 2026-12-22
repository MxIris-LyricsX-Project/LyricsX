import Combine
import Foundation
import LyricsFoundation
import LyricsSettings
import LyricsUtilities
import MusicPlayer

/// Keeps the offset the user sets for a track.
///
/// Puts a remembered offset back when the track's local lyrics go on screen,
/// remembers a new one until the lyrics' source holds it, and has it written
/// into Music when the track ends. Lyrics from a search have no local source
/// and are left to `Lyrics.persist()`, which saves them with their offset.
///
/// Everything here runs on `DispatchQueue.lyricsDisplay`.
public final class TrackLyricsOffsetCoordinator {
    /// Where the local lyrics on screen came from. The source stays the same
    /// when a translated copy takes the lyrics' place.
    private struct DisplayedSource {
        weak var lyrics: Lyrics?
        let trackIdentifier: String
        let loaded: LoadedLocalLyrics
        /// Set when the lyrics are embedded in a track Music plays.
        let pinnedTrack: MusicLyricsWriter.PinnedMusicTrack?
    }

    @Dependency(\.settingsSnapshot) private var settingsSnapshot

    private let userDefaults: UserDefaults
    private let musicWriter: MusicLyricsWriter
    private let activePlayerName: () -> MusicPlayerName?

    private var displayedSource: DisplayedSource?
    private var saveObservation: AnyCancellable?

    public init(
        musicWriter: MusicLyricsWriter,
        userDefaults: UserDefaults = defaults,
        activePlayerName: @escaping () -> MusicPlayerName? = { selectedPlayer.name }
    ) {
        self.musicWriter = musicWriter
        self.userDefaults = userDefaults
        self.activePlayerName = activePlayerName
        self.saveObservation = LyricsSaveEvents.didSave.sink { [weak self] save in
            self?.note(save)
        }
    }

    /// Prepares `loaded` for the screen: puts back the offset remembered for
    /// it, and follows its lyrics from here on.
    public func display(_ loaded: LoadedLocalLyrics, for track: MusicTrack) {
        var pinnedTrack: MusicLyricsWriter.PinnedMusicTrack?
        if loaded.source.isEmbedded, activePlayerName() == .appleMusic {
            // Even while the switch is off: the user may turn it on mid-song.
            pinnedTrack = musicWriter.pin(track)
        }
        displayedSource = DisplayedSource(
            lyrics: loaded.lyrics,
            trackIdentifier: track.id,
            loaded: loaded,
            pinnedTrack: pinnedTrack
        )
        guard let restoration = storedOffsets.restoration(
            for: track.id,
            source: loaded.source,
            writesBackInPlace: loaded.source.fileURL.map { settingsSnapshot.lyricsPersistRewritesFileInPlace($0) } ?? false
        ) else {
            return
        }
        loaded.lyrics.offset = restoration.displayedOffset
        if restoration.needsPersist {
            loaded.lyrics.metadata.needsPersist = true
        }
    }

    /// Remembers the offset the user just set on `lyrics`.
    public func recordAdjustment(_ offset: Int, on lyrics: Lyrics) {
        guard let displayedSource, displayedSource.lyrics === lyrics else { return }
        var offsets = storedOffsets
        if offsets.recordAdjustment(
            offset,
            for: displayedSource.trackIdentifier,
            source: displayedSource.loaded.source,
            at: Date()
        ) {
            storedOffsets = offsets
        }
    }

    /// `translatedLyrics` is about to replace `lyrics` on screen. It is still
    /// the same source's lyrics, so later adjustments belong to that source.
    public func noteTranslatedCopy(_ translatedLyrics: Lyrics, of lyrics: Lyrics?) {
        guard let lyrics, displayedSource?.lyrics === lyrics else { return }
        displayedSource?.lyrics = translatedLyrics
    }

    /// The track showing `lyrics` is ending. An offset set on the lyrics
    /// embedded in it goes into Music now if the user allows that, and stays
    /// remembered until Music is seen to hold it.
    public func finishTrack(displaying lyrics: Lyrics?) {
        defer { displayedSource = nil }
        guard let displayedSource,
              let lyrics,
              displayedSource.lyrics === lyrics,
              let pinnedTrack = displayedSource.pinnedTrack,
              let originalText = displayedSource.loaded.embeddedText,
              settingsSnapshot.current.general.writeBackOffsetsToEmbeddedLyrics else {
            return
        }
        let trackIdentifier = displayedSource.trackIdentifier
        let source = displayedSource.loaded.source
        let offset = lyrics.offset
        guard offset != source.displayedOffset else { return }
        musicWriter.writeBackOffset(offset, into: originalText, of: pinnedTrack) { [weak self] in
            DispatchQueue.lyricsDisplay.async {
                guard let self else { return }
                var offsets = self.storedOffsets
                if offsets.recordEmbeddedWriteBack(for: trackIdentifier, source: source, displayedOffset: offset) {
                    self.storedOffsets = offsets
                }
            }
        }
    }

    private func note(_ save: LyricsSaveEvents.Save) {
        guard let displayedSource, displayedSource.loaded.source.fileURL == save.fileURL else { return }
        let loaded = displayedSource.loaded
        var offsets = storedOffsets
        guard displayedSource.lyrics === save.lyrics else {
            // Other lyrics were saved over the file. Even with the same words
            // and times, the offset was not set on them.
            if offsets.forgetAdjustment(for: displayedSource.trackIdentifier, source: loaded.source) {
                storedOffsets = offsets
            }
            return
        }
        guard let savedLyrics = Lyrics(save.contents),
              let writeBack = offsets.recordWriteBack(
                  for: displayedSource.trackIdentifier,
                  source: loaded.source,
                  savedFileURL: save.fileURL,
                  savedLyrics: savedLyrics,
                  displayedOffset: save.lyrics.offset
              ) else {
            return
        }
        if writeBack.removedOverride {
            storedOffsets = offsets
        }
        // The menu may still hold the lyrics a translated copy replaced.
        loaded.source = writeBack.source
        loaded.lyrics.offset = writeBack.source.displayedOffset
    }

    private var storedOffsets: TrackLyricsOffsets {
        get { TrackLyricsOffsets(table: userDefaults[.trackLyricsOffsets]) }
        set { userDefaults[.trackLyricsOffsets] = newValue.table }
    }
}
