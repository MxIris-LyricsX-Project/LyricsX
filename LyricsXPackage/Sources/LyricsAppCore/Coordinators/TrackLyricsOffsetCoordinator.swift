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
/// until they are saved; their offset is then theirs in the library.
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
    /// Lyrics as their last save left them in a file, by the lyrics saved. The
    /// search panel saves for other tracks too, so one is not enough.
    private let savedLyrics = NSMapTable<Lyrics, LoadedLocalLyrics>(
        keyOptions: [.weakMemory, .objectPointerPersonality],
        valueOptions: .strongMemory
    )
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

    /// Remembers the offset the user just set on `lyrics`, which are on screen
    /// for the track `trackIdentifier`.
    public func recordAdjustment(_ offset: Int, on lyrics: Lyrics, trackIdentifier: String?) {
        if displayedSource?.lyrics !== lyrics, let trackIdentifier {
            followSavedLyrics(lyrics, trackIdentifier: trackIdentifier)
        }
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

    /// Lyrics picked from a search are saved at once. From then on the file is
    /// their source, as if they had been read from it.
    private func followSavedLyrics(_ lyrics: Lyrics, trackIdentifier: String) {
        guard let loaded = savedLyrics.object(forKey: lyrics) else { return }
        displayedSource = DisplayedSource(
            lyrics: lyrics,
            trackIdentifier: trackIdentifier,
            loaded: loaded,
            pinnedTrack: nil
        )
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
        defer {
            displayedSource = nil
            savedLyrics.removeAllObjects()
        }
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
        guard let lyricsInFile = Lyrics(save.contents) else { return }
        let source = TrackLyricsOffsets.Source(
            savedLyrics: lyricsInFile,
            fileURL: save.fileURL,
            displayedOffset: save.lyrics.offset
        )
        let saved = LoadedLocalLyrics(lyrics: lyricsInFile)
        saved.source = source
        savedLyrics.setObject(saved, forKey: save.lyrics)

        let storedOffsets = storedOffsets
        var offsets = storedOffsets
        // The file now says what whoever saved it meant it to say. An offset
        // remembered for the very same lyrics there was set on an earlier copy.
        offsets.forgetAdjustments(in: source)
        if let displayedSource, displayedSource.loaded.source.fileURL == save.fileURL {
            let loaded = displayedSource.loaded
            _ = offsets.forgetAdjustment(for: displayedSource.trackIdentifier, source: loaded.source)
            if displayedSource.lyrics === save.lyrics {
                loaded.source = source
                // The menu may still hold the lyrics a translated copy replaced.
                loaded.lyrics.offset = save.lyrics.offset
            }
        }
        if offsets != storedOffsets {
            self.storedOffsets = offsets
        }
    }

    private var storedOffsets: TrackLyricsOffsets {
        get { TrackLyricsOffsets(table: userDefaults[.trackLyricsOffsets]) }
        set { userDefaults[.trackLyricsOffsets] = newValue.table }
    }
}
