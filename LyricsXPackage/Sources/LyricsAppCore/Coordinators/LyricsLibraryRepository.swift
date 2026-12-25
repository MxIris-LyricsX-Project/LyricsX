import Foundation
import LyricsFoundation
import LyricsSettings
import MusicPlayer

/// Local lyrics as read, with the source they came from.
///
/// A class because the Local Lyrics menu's choices and the display share one:
/// once an offset is written into the source, both have to know.
public final class LoadedLocalLyrics {
    public let lyrics: Lyrics
    /// The text the player supplied, for lyrics embedded in the track.
    public let embeddedText: String?
    /// Changed on `DispatchQueue.lyricsDisplay` once the lyrics are on screen.
    public internal(set) var source: TrackLyricsOffsets.Source

    init(lyrics: Lyrics, embeddedText: String? = nil) {
        self.lyrics = lyrics
        self.embeddedText = embeddedText
        self.source = TrackLyricsOffsets.Source(
            lyrics: lyrics,
            fileURL: lyrics.metadata.localURL,
            isEmbedded: embeddedText != nil
        )
    }
}

/// Lyrics the Local Lyrics menu can put on screen, already read and
/// prepared the way the automatic lookup prepares them.
public struct LocalLyricsChoice {
    public let source: LocalLyricsSource
    /// The copy in LyricsX's own library, as opposed to a file beside the track.
    public let isLibraryFile: Bool
    public let loaded: LoadedLocalLyrics

    public init(source: LocalLyricsSource, isLibraryFile: Bool, loaded: LoadedLocalLyrics) {
        self.source = source
        self.isLibraryFile = isLibraryFile
        self.loaded = loaded
    }
}

/// What the automatic lookup reads before running an online search, with the
/// table of hand picks left out of it.
public struct AutomaticLocalLookupResult {
    public let source: LocalLyricsSource
    public let loaded: LoadedLocalLyrics
    /// `false` for a plain `.lrc` in the library: it goes on screen, but
    /// the search still runs and may replace it.
    public let endsLookup: Bool

    public init(source: LocalLyricsSource, loaded: LoadedLocalLyrics, endsLookup: Bool) {
        self.source = source
        self.loaded = loaded
        self.endsLookup = endsLookup
    }
}

/// Manages local lyrics lookup (hand-pick overrides, embedded track lyrics,
/// beside-track files, library cache), local source enumeration, selection
/// memory, and drag/drop or paste import parsing.
public final class LyricsLibraryRepository {
    @Dependency(\.settingsSnapshot) private var settingsSnapshot
    @Dependency(\.lyricsAppConfiguration) private var configuration

    private let scriptingQueue: DispatchQueue
    private let userDefaults: UserDefaults
    private let musicIsPlaying: (MusicTrack) -> Bool

    private struct LookupCandidateFile {
        let fileURL: URL
        let isSecurityScoped: Bool
        let allowsFurtherSearching: Bool
        let isLibraryFile: Bool
    }

    public init(
        scriptingQueue: DispatchQueue,
        userDefaults: UserDefaults = defaults,
        musicIsPlaying: @escaping (MusicTrack) -> Bool
    ) {
        self.scriptingQueue = scriptingQueue
        self.userDefaults = userDefaults
        self.musicIsPlaying = musicIsPlaying
    }

    /// Parses raw LRC/LRCX or TTML content for import. Picks the parser by
    /// file extension first (`.ttml`), or auto-detects `<tt` for pasted text.
    public static func parseImportedLyrics(
        _ lyricsString: String,
        filePath: String? = nil,
        errorDomain: String? = nil
    ) throws -> Lyrics {
        let isTTML: Bool = {
            if let filePath {
                return (filePath as NSString).pathExtension.lowercased() == "ttml"
            }
            return lyricsString.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("<tt")
        }()
        let parsed: Lyrics? = isTTML ? Lyrics(ttmlContent: lyricsString) : Lyrics(lyricsString)
        guard let lyrics = parsed else {
            @Dependency(\.lyricsAppConfiguration) var configuration
            let resolvedErrorDomain = errorDomain ?? configuration.errorDomain
            let errorUserInfo = [
                NSLocalizedDescriptionKey: "Invalid lyric file",
                NSLocalizedRecoverySuggestionErrorKey: "Please try another one.",
            ]
            throw NSError(domain: resolvedErrorDomain, code: 0, userInfo: errorUserInfo)
        }
        return lyrics
    }

    /// The lyrics the user picked by hand for `track`, read from wherever the
    /// pick was: a file, or the lyrics embedded in the track.
    public func loadUserSelectedLyrics(
        for track: MusicTrack,
        title: String,
        artist: String
    ) -> LoadedLocalLyrics? {
        switch LyricsSelectionOverrideTable.selection(forTrackId: track.id, in: userDefaults[.lyricsSelectionOverrides]) {
        case .file(let fileURL):
            return loadLyrics(
                at: fileURL,
                securityScopedURL: settingsSnapshot.lyricsSecurityScopedDirectory(containing: fileURL),
                title: title,
                artist: artist
            )
        case .embedded:
            return track.lyrics.flatMap { loadEmbeddedLyrics($0, title: title, artist: artist) }
        case nil:
            return nil
        }
    }

    /// The first local lyrics the automatic lookup puts on screen for `track`:
    /// embedded lyrics, `.lrcx`/`.lrc` beside the track, then the library.
    public func automaticLocalLookup(
        for track: MusicTrack,
        title: String,
        artist: String
    ) -> AutomaticLocalLookupResult? {
        let generalSettings = settingsSnapshot.current.general
        var candidateLyricsFiles: [LookupCandidateFile] = []

        if generalSettings.loadLyricsBesideTrack {
            if let embeddedLyrics = track.lyrics,
               let loaded = loadEmbeddedLyrics(embeddedLyrics, title: title, artist: artist) {
                return AutomaticLocalLookupResult(source: .embedded, loaded: loaded, endsLookup: true)
            }
            if let besideTrackBaseURL = track.localFileURL?.deletingPathExtension() {
                candidateLyricsFiles += [
                    LookupCandidateFile(
                        fileURL: besideTrackBaseURL.appendingPathExtension("lrcx"),
                        isSecurityScoped: false,
                        allowsFurtherSearching: false,
                        isLibraryFile: false
                    ),
                    LookupCandidateFile(
                        fileURL: besideTrackBaseURL.appendingPathExtension("lrc"),
                        isSecurityScoped: false,
                        allowsFurtherSearching: false,
                        isLibraryFile: false
                    ),
                ]
            }
        }

        candidateLyricsFiles += librarySearchFiles(title: title, artist: artist)

        for candidateFile in candidateLyricsFiles {
            guard let loaded = loadLyrics(
                at: candidateFile.fileURL,
                securityScopedURL: candidateFile.isSecurityScoped ? candidateFile.fileURL : nil,
                title: title,
                artist: artist
            ) else {
                continue
            }
            if candidateFile.isLibraryFile,
               generalSettings.ignoreCachedLyricsLibrary,
               !loaded.lyrics.isUserPicked {
                continue
            }
            return AutomaticLocalLookupResult(
                source: .file(candidateFile.fileURL),
                loaded: loaded,
                endsLookup: !candidateFile.allowsFurtherSearching
            )
        }
        return nil
    }

    /// Fallback lookup against the cached library when `ignoreCachedLyricsLibrary`
    /// is enabled and the online search turned up nothing.
    public func loadLibraryFallbackLyrics(title: String, artist: String) -> LoadedLocalLyrics? {
        guard settingsSnapshot.current.general.ignoreCachedLyricsLibrary else {
            return nil
        }
        for candidateFile in librarySearchFiles(title: title, artist: artist) {
            if let loaded = loadLyrics(
                at: candidateFile.fileURL,
                securityScopedURL: candidateFile.isSecurityScoped ? candidateFile.fileURL : nil,
                title: title,
                artist: artist
            ) {
                return loaded
            }
        }
        return nil
    }

    /// Writes a hand pick for `track` into the override table, or drops it when
    /// the automatic lookup already settles on the same source.
    public func rememberSelection(_ pick: LocalLyricsSource, for track: MusicTrack) {
        scriptingQueue.async { [self] in
            var automaticLookupResult: LocalLyricsSource?
            if musicIsPlaying(track),
               let lookupResult = automaticLocalLookup(for: track, title: track.title ?? "", artist: track.artist ?? ""),
               lookupResult.endsLookup,
               musicIsPlaying(track) {
                automaticLookupResult = lookupResult.source
            }
            userDefaults[.lyricsSelectionOverrides] = LyricsSelectionOverrideTable.remembering(
                pick,
                forTrackId: track.id,
                automaticLookupResult: automaticLookupResult,
                in: userDefaults[.lyricsSelectionOverrides],
                at: Date()
            )
        }
    }

    /// Every local source `track` has, in lookup order: embedded lyrics,
    /// `.lrcx` / `.lrc` beside the track, and the library copy. Call off main thread.
    public func localLyricsChoices(for track: MusicTrack) -> [LocalLyricsChoice] {
        let title = track.title ?? ""
        let artist = track.artist ?? ""
        var choices: [LocalLyricsChoice] = []
        if let embeddedLyrics = track.lyrics,
           let loaded = loadEmbeddedLyrics(embeddedLyrics, title: title, artist: artist) {
            choices.append(LocalLyricsChoice(source: .embedded, isLibraryFile: false, loaded: loaded))
        }
        if let besideTrackBaseURL = track.localFileURL?.deletingPathExtension() {
            for pathExtension in ["lrcx", "lrc"] {
                let fileURL = besideTrackBaseURL.appendingPathExtension(pathExtension)
                if let loaded = loadLyrics(at: fileURL, securityScopedURL: nil, title: title, artist: artist) {
                    choices.append(LocalLyricsChoice(source: .file(fileURL), isLibraryFile: false, loaded: loaded))
                }
            }
        }
        for candidateFile in librarySearchFiles(title: title, artist: artist)
            where !choices.contains(where: { $0.source == .file(candidateFile.fileURL) }) {
            if let loaded = loadLyrics(
                at: candidateFile.fileURL,
                securityScopedURL: candidateFile.isSecurityScoped ? candidateFile.fileURL : nil,
                title: title,
                artist: artist
            ) {
                choices.append(LocalLyricsChoice(source: .file(candidateFile.fileURL), isLibraryFile: true, loaded: loaded))
                break
            }
        }
        return choices
    }

    /// The lyrics now in the file `lyrics` came from, when someone has changed
    /// it since; `nil` when nobody has, or it no longer reads as lyrics.
    public func lyricsEditedElsewhere(since lyrics: Lyrics) -> LoadedLocalLyrics? {
        guard LyricsFileRevisions.fileWasChangedElsewhere(since: lyrics),
              let fileURL = lyrics.metadata.localURL else {
            return nil
        }
        return loadLyrics(
            at: fileURL,
            securityScopedURL: settingsSnapshot.lyricsSecurityScopedDirectory(containing: fileURL),
            title: lyrics.metadata.title ?? "",
            artist: lyrics.metadata.artist ?? ""
        )
    }

    /// The lyrics the user wrote into `track`'s file in the library, when it
    /// holds any that read as lyrics.
    public func lyricsWrittenByTheUser(for track: MusicTrack) -> Lyrics? {
        guard let fileURL = settingsSnapshot.lyricsSavingDestination(title: track.title, artist: track.artist)?.fileURL,
              LyricsFileRevisions.holdsWorkOfTheUser(at: fileURL) else {
            return nil
        }
        return loadLyrics(
            at: fileURL,
            securityScopedURL: settingsSnapshot.lyricsSecurityScopedDirectory(containing: fileURL),
            title: track.title ?? "",
            artist: track.artist ?? ""
        )?.lyrics
    }

    /// Prepares imported lyrics for `track`, throwing if parsing fails or no
    /// track is playing.
    public func prepareImportedLyrics(
        _ lyricsString: String,
        filePath: String?,
        for track: MusicTrack?
    ) throws -> (lyrics: Lyrics, track: MusicTrack) {
        let lyrics = try Self.parseImportedLyrics(
            lyricsString,
            filePath: filePath,
            errorDomain: configuration.errorDomain
        )
        guard let track else {
            let errorUserInfo = [
                NSLocalizedDescriptionKey: "No music playing",
                NSLocalizedRecoverySuggestionErrorKey: "Play a music and try again.",
            ]
            throw NSError(domain: configuration.errorDomain, code: 0, userInfo: errorUserInfo)
        }
        lyrics.metadata.title = track.title
        lyrics.metadata.artist = track.artist
        lyrics.applyQQMusicKanaFurigana()
        lyrics.filtrate()
        lyrics.recognizeLanguage()
        lyrics.markAsUserPicked(origin: .import)
        lyrics.metadata.needsPersist = true
        lyrics.cacheQualityBeforeDisplay()
        return (lyrics, track)
    }

    private func librarySearchFiles(title: String, artist: String) -> [LookupCandidateFile] {
        let (directoryURL, isSecurityScoped) = settingsSnapshot.lyricsSavingPath()
        let baseURLs = LyricsStoragePolicy
            .libraryFileBaseNameCandidates(title: title, artist: artist)
            .map { directoryURL.appendingPathComponent($0) }
        return baseURLs.map {
            LookupCandidateFile(
                fileURL: $0.appendingPathExtension("lrcx"),
                isSecurityScoped: isSecurityScoped,
                allowsFurtherSearching: false,
                isLibraryFile: true
            )
        } + baseURLs.map {
            LookupCandidateFile(
                fileURL: $0.appendingPathExtension("lrc"),
                isSecurityScoped: isSecurityScoped,
                allowsFurtherSearching: true,
                isLibraryFile: true
            )
        }
    }

    private func loadLyrics(
        at fileURL: URL,
        securityScopedURL: URL?,
        title: String,
        artist: String
    ) -> LoadedLocalLyrics? {
        if let securityScopedURL {
            guard securityScopedURL.startAccessingSecurityScopedResource() else {
                return nil
            }
        }
        defer {
            securityScopedURL?.stopAccessingSecurityScopedResource()
        }
        guard let fileContents = try? String(contentsOf: fileURL, encoding: .utf8),
              let lyrics = Lyrics(fileContents) else {
            return nil
        }
        lyrics.metadata.localURL = fileURL
        lyrics.metadata.localFileFingerprint = StableFingerprint.hexadecimal(of: fileContents)
        lyrics.metadata.title = title
        lyrics.metadata.artist = artist
        lyrics.applyQQMusicKanaFurigana()
        lyrics.filtrate()
        lyrics.recognizeLanguage()
        lyrics.cacheQualityBeforeDisplay()
        return LoadedLocalLyrics(lyrics: lyrics)
    }

    private func loadEmbeddedLyrics(
        _ embeddedLyrics: String,
        title: String,
        artist: String
    ) -> LoadedLocalLyrics? {
        guard !embeddedLyrics.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let lyrics = Lyrics(embeddedLyrics) else {
            return nil
        }
        if lyrics.metadata.title == nil || lyrics.metadata.title?.isEmpty == true {
            lyrics.metadata.title = title
        }
        if lyrics.metadata.artist == nil || lyrics.metadata.artist?.isEmpty == true {
            lyrics.metadata.artist = artist
        }
        lyrics.applyQQMusicKanaFurigana()
        lyrics.filtrate()
        lyrics.recognizeLanguage()
        lyrics.cacheQualityBeforeDisplay()
        return LoadedLocalLyrics(lyrics: lyrics, embeddedText: embeddedLyrics)
    }
}
