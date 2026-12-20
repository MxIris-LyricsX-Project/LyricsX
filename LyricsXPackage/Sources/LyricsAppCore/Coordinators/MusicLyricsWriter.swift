import Foundation
import LyricsFoundation
import LyricsSettings
import MusicPlayer

/// Owns the serial Apple Events scripting queue used to write and remove
/// lyrics in Apple Music / iTunes without blocking the main thread.
public final class MusicLyricsWriter {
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

    private static let excessiveNewlinesExpression = try! NSRegularExpression(pattern: #"\n{3,}"#)

    public init(
        userDefaults: UserDefaults = defaults,
        player: @escaping () -> MusicPlayers.Selected = { selectedPlayer }
    ) {
        self.userDefaults = userDefaults
        self.player = player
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
            guard musicIsPlaying(track), let scriptingBridgeTrack = player().currentTrack?.originalTrack else {
                return
            }
            if automatically {
                let lyricsInMusic = scriptingBridgeTrack.value(forKey: "lyrics") as? String
                guard MusicLyricsWriteRecord.allowsAutomaticWrite(
                    over: lyricsInMusic,
                    forTrackId: track.id,
                    in: userDefaults[.lyricsWrittenToMusic]
                ) else {
                    return
                }
            }
            scriptingBridgeTrack.setValue(content, forKey: "lyrics")
            lastLyricsWrittenToMusic = (track.id, content)
            userDefaults[.lyricsWrittenToMusic] = MusicLyricsWriteRecord.recording(
                content,
                forTrackId: track.id,
                in: userDefaults[.lyricsWrittenToMusic],
                at: Date()
            )
        }
    }

    /// Takes rejected lyrics back out of Music, where automatic writing may
    /// have put them — and nothing else: whatever Music holds for the track
    /// stays unless it is still exactly what LyricsX wrote there.
    public func removeRejectedLyrics(
        of track: MusicTrack,
        currentLyrics: Lyrics?
    ) {
        guard player().name == .appleMusic else {
            return
        }
        let rejectedLyricsContent = currentLyrics.map { formattedContent(for: $0) }
        scriptingQueue.async { [self] in
            guard musicIsPlaying(track) else {
                return
            }
            var contentsLyricsXWrote: [String] = []
            if let lastLyricsWrittenToMusic, lastLyricsWrittenToMusic.trackIdentifier == track.id {
                contentsLyricsXWrote.append(lastLyricsWrittenToMusic.content)
            }
            if let rejectedLyricsContent {
                contentsLyricsXWrote.append(rejectedLyricsContent)
            }
            let lyricsInMusic = track.lyrics
            guard MusicLyricsWriteRecord.lyricsXWrote(
                lyricsInMusic,
                forTrackId: track.id,
                in: userDefaults[.lyricsWrittenToMusic]
            ) || LyricsStoragePolicy.clearsLyricsInMusicWhenRejected(
                lyricsInMusic: lyricsInMusic,
                contentsLyricsXWrote: contentsLyricsXWrote
            ) else {
                return
            }
            track.setLyrics("")
        }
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
            content = convertChineseText(lyrics.legacyDescription)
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
