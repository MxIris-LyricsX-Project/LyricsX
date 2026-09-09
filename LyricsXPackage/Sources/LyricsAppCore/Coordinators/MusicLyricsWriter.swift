import AppKit
import LyricsFoundation
import LyricsSettings
import MusicPlayer
import ScriptingBridge

/// Owns the serial Apple Events scripting queue used to write and remove
/// lyrics in Apple Music / iTunes without blocking the main thread.
public final class MusicLyricsWriter {
    /// The lyrics field of one song in Music.
    public struct LyricsField {
        let hasLocalFile: () -> Bool
        let read: () -> String?
        let replace: (String) -> Void

        /// - Parameter hasLocalFile: Whether the song has a file of its own.
        ///   Music keeps nothing written to the lyrics of a streamed one.
        public init(
            hasLocalFile: @escaping () -> Bool,
            read: @escaping () -> String?,
            replace: @escaping (String) -> Void
        ) {
            self.hasLocalFile = hasLocalFile
            self.read = read
            self.replace = replace
        }
    }

    /// A song in Music that a later write still reaches after Music has moved
    /// on to the next one.
    public final class PinnedMusicTrack {
        fileprivate let trackIdentifier: String
        /// Touched on `scriptingQueue` only. Stays `nil` when the song could
        /// not be looked up, and nothing is written then.
        fileprivate var lyricsField: LyricsField?

        fileprivate init(trackIdentifier: String) {
            self.trackIdentifier = trackIdentifier
        }
    }

    @Dependency(\.settingsSnapshot) private var settingsSnapshot
    @Dependency(\.lyricsAppEnvironment) private var environment

    /// Serial queue shared with `LyricsLibraryRepository.rememberSelection` so
    /// ScriptingBridge reads/writes and hand-pick table updates stay strictly ordered.
    public let scriptingQueue = DispatchQueue(label: "LyricsX.MusicScripting", qos: .userInitiated)

    /// What `writeLyrics` last put into Music, and into which track.
    /// Touched on `scriptingQueue` only.
    private var lastLyricsWrittenToMusic: (trackIdentifier: String, content: String)?

    private let userDefaults: UserDefaults
    private let player: () -> MusicPlayers.Selected
    private let lyricsField: (MusicTrack) -> LyricsField?
    private let musicIsRunning: () -> Bool

    private static let excessiveNewlinesExpression = try! NSRegularExpression(pattern: #"\n{3,}"#)

    public init(
        userDefaults: UserDefaults = defaults,
        player: @escaping () -> MusicPlayers.Selected = { selectedPlayer },
        lyricsField: @escaping (MusicTrack) -> LyricsField? = MusicLyricsWriter.lyricsFieldInMusic(of:),
        musicIsRunning: @escaping () -> Bool = MusicLyricsWriter.musicIsRunning
    ) {
        self.userDefaults = userDefaults
        self.player = player
        self.lyricsField = lyricsField
        self.musicIsRunning = musicIsRunning
    }

    /// Whether Music plays `track` right now. The scripting object behind a
    /// track reads and writes whatever Music plays *now*, not the track it
    /// came with, so Music itself is asked for the persistent ID too.
    public func musicIsPlaying(_ track: MusicTrack) -> Bool {
        let activePlayer = player()
        guard let playingTrack = activePlayer.currentTrack, playingTrack.id == track.id else {
            return false
        }
        guard activePlayer.name == .appleMusic,
              let scriptingBridgeTrack = playingTrack.originalTrack,
              scriptingBridgeTrack.responds(to: Selector(("persistentID"))) else {
            return true
        }
        return scriptingBridgeTrack.value(forKey: "persistentID") as? String == track.id
    }

    /// Writes `lyrics` into Music's lyrics field for `track`.
    ///
    /// The song is looked up once and then written to by itself: Music can move
    /// on between two Apple Events, and the lyrics would go into the next song.
    public func writeLyrics(
        _ lyrics: Lyrics,
        for track: MusicTrack,
        automatically: Bool
    ) {
        guard player().name == .appleMusic else {
            return
        }
        // Read on the caller's queue (where the lyrics on screen are read), not on `scriptingQueue`.
        let content = formattedContent(for: lyrics)
        scriptingQueue.async { [self] in
            guard musicIsPlaying(track),
                  let lyricsField = lyricsField(track) ?? (automatically ? nil : lyricsFieldOfPlayingSong(track)) else {
                return
            }
            if automatically {
                guard MusicLyricsWriteRecord.allowsAutomaticWrite(
                    over: lyricsField.read(),
                    forTrackId: track.id,
                    in: userDefaults[.lyricsWrittenToMusic]
                ) else {
                    return
                }
            }
            lyricsField.replace(content)
            recordWrite(content, forTrackIdentifier: track.id)
        }
    }

    // MARK: - Embedded Lyrics Offset

    /// Looks `track` up in Music while it still plays, for `writeBackOffset`.
    /// The lookup and the write share `scriptingQueue`, so the lookup is done
    /// by the time the write needs it.
    public func pin(_ track: MusicTrack) -> PinnedMusicTrack {
        let pinnedTrack = PinnedMusicTrack(trackIdentifier: track.id)
        scriptingQueue.async { [self] in
            pinnedTrack.lyricsField = lyricsField(track)
        }
        return pinnedTrack
    }

    /// Moves `offset` into the line times of the lyrics embedded in
    /// `pinnedTrack`, working on `originalText`, the text Music supplied.
    /// Writes nothing unless Music still holds exactly that text.
    ///
    /// `completion` runs on `scriptingQueue`, and only once Music has been
    /// read back and holds what was written.
    public func writeBackOffset(
        _ offset: Int,
        into originalText: String,
        of pinnedTrack: PinnedMusicTrack,
        completion: @escaping () -> Void
    ) {
        scriptingQueue.async { [self] in
            // Quitting Music ends the track too, and an Apple Event sent then
            // would launch it again.
            guard let lyricsField = pinnedTrack.lyricsField,
                  musicIsRunning(),
                  lyricsField.hasLocalFile(),
                  let storedText = EmbeddedLyricsWriteBack.write(
                      original: originalText,
                      offset: offset,
                      read: lyricsField.read,
                      replace: lyricsField.replace
                  ) else {
                return
            }
            // LyricsX's own export stays its own; shifting the user's lyrics
            // does not make them LyricsX's to overwrite or remove.
            if hasRecordedWrite(originalText, forTrackIdentifier: pinnedTrack.trackIdentifier) {
                recordWrite(storedText, forTrackIdentifier: pinnedTrack.trackIdentifier)
            }
            completion()
        }
    }

    /// The scripting object that came with `track` names whatever Music plays
    /// now, so it is resolved to the song itself, which has to be `track`.
    public static func lyricsFieldInMusic(of track: MusicTrack) -> LyricsField? {
        resolvedMusicTrack(track).map(lyricsField(of:))
    }

    /// `track` with its scripting object resolved to the song itself, so what
    /// is read from it stays `track`'s after Music moves on; `nil` when the
    /// song is not `track` (Music moved on before the lookup) or cannot be
    /// looked up. Blocks on Music; call it on `scriptingQueue`.
    static func resolvedMusicTrack(_ track: MusicTrack) -> MusicTrack? {
        guard let resolvedTrack = track.originalSBTrack?.get() as? SBObject,
              resolvedTrack.responds(to: Selector(("persistentID"))),
              resolvedTrack.value(forKey: "persistentID") as? String == track.id else {
            return nil
        }
        var pinnedTrack = track
        pinnedTrack.originalTrack = resolvedTrack
        return pinnedTrack
    }

    /// The file `track` plays from. A player that names the file with the
    /// track gives it as it came; in Music the song is resolved first
    /// (`resolvedMusicTrack`), since the scripting object would give the file
    /// of whatever plays by the time it answers. `nil` for a URL that is no
    /// file: Vox's is passed on unchecked. Call it on `scriptingQueue`.
    func localFileURL(of track: MusicTrack) -> URL? {
        if let fileURL = track.fileURL {
            return fileURL.isFileURL ? fileURL : nil
        }
        guard player().name == .appleMusic else {
            return nil
        }
        return Self.resolvedMusicTrack(track)?.localFileURL
    }

    /// The lyrics field of whatever Music plays, as long as that is `track`: for
    /// a song Music does not resolve, as LXMusicTrack found with streamed ones.
    /// Music can still move on before the write, so this is for a write the user
    /// asks for, not for automatic ones, which are to miss a song sooner than
    /// hit the next one.
    private func lyricsFieldOfPlayingSong(_ track: MusicTrack) -> LyricsField? {
        guard musicIsPlaying(track), let playingTrack = player().currentTrack, playingTrack.originalTrack != nil else {
            return nil
        }
        return Self.lyricsField(of: playingTrack)
    }

    private static func lyricsField(of track: MusicTrack) -> LyricsField {
        LyricsField(
            hasLocalFile: { track.localFileURL != nil },
            read: { track.lyrics },
            replace: { track.setLyrics($0) }
        )
    }

    public static func musicIsRunning() -> Bool {
        NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Music").contains { !$0.isTerminated }
    }

    // MARK: - Write Record

    private func recordWrite(_ content: String, forTrackIdentifier trackIdentifier: String) {
        lastLyricsWrittenToMusic = (trackIdentifier, content)
        userDefaults[.lyricsWrittenToMusic] = MusicLyricsWriteRecord.recording(
            content,
            forTrackId: trackIdentifier,
            in: userDefaults[.lyricsWrittenToMusic],
            at: Date()
        )
    }

    /// Whether LyricsX put `lyricsInMusic` there. Only an actual write says so:
    /// the lyrics on screen can be the user's own, read from Music, and then
    /// exporting them gives the very text Music holds.
    private func hasRecordedWrite(_ lyricsInMusic: String?, forTrackIdentifier trackIdentifier: String) -> Bool {
        MusicLyricsWriteRecord.hasRecordedWrite(
            lyricsInMusic,
            forTrackIdentifier: trackIdentifier,
            in: userDefaults[.lyricsWrittenToMusic],
            lastWrite: lastLyricsWrittenToMusic
        )
    }

    /// Takes rejected lyrics back out of Music, where automatic writing may
    /// have put them — and nothing else: whatever Music holds for the track
    /// stays unless it is still exactly what LyricsX wrote there.
    public func removeRejectedLyrics(of track: MusicTrack) {
        guard player().name == .appleMusic else {
            return
        }
        scriptingQueue.async { [self] in
            guard musicIsPlaying(track), let lyricsField = lyricsField(track) else {
                return
            }
            takeBackLyrics(from: lyricsField, forTrackIdentifier: track.id)
        }
    }

    /// Empties `lyricsField` if a recorded write put there what it holds.
    package func takeBackLyrics(from lyricsField: LyricsField, forTrackIdentifier trackIdentifier: String) {
        guard hasRecordedWrite(lyricsField.read(), forTrackIdentifier: trackIdentifier) else {
            return
        }
        lyricsField.replace("")
    }

    public func formattedContent(for lyrics: Lyrics) -> String {
        let labSettings = settingsSnapshot.current.lab
        return Self.formattedMusicLyricsContent(
            for: lyrics,
            convertToPlainLRC: labSettings.writeiTunesConvertToPlainLRC,
            includeTranslation: labSettings.writeiTunesWithTranslation,
            convertChineseText: environment.convertChineseText
        )
    }

    /// Formats `lyrics` for Apple Music's lyrics field under the given flags.
    /// Plain LRC carries the offset in its line times where it can: other
    /// players read the field too, and many ignore an `[offset:]` tag.
    public static func formattedMusicLyricsContent(
        for lyrics: Lyrics,
        convertToPlainLRC: Bool,
        includeTranslation: Bool,
        convertChineseText: (String) -> String = { $0 }
    ) -> String {
        let content: String
        if convertToPlainLRC {
            // Preserve legacy LRC formatting while still applying Chinese conversion.
            // Translations are intentionally not appended for plain LRC export.
            content = convertChineseText((lyrics.withOffsetInLineTimes ?? lyrics).legacyDescription)
        } else {
            content = lyrics.lines.map { line -> String in
                var renderedLine = convertChineseText(line.content)
                if includeTranslation, let translation = lyrics.displayTranslation(for: line) {
                    renderedLine += "\n" + convertChineseText(translation)
                }
                return renderedLine
            }.joined(separator: "\n")
        }
        let fullRange = NSRange(location: 0, length: (content as NSString).length)
        return excessiveNewlinesExpression.stringByReplacingMatches(
            in: content,
            options: [],
            range: fullRange,
            withTemplate: "\n\n"
        )
    }
}
