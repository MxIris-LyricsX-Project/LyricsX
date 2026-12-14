import AppKit
import LyricsXFoundation
import LyricsXSettings
import MusicPlayer
import Regex

extension MusicPlayerName {
    init?(index: Int) {
        switch index {
        case 0: self = .appleMusic
        case 1: self = .spotify
        case 2: self = .vox
        case 3: self = .audirvana
        case 4: self = .swinsian
        default: return nil
        }
    }

    var icon: NSImage {
        switch self {
        case .appleMusic: return #imageLiteral(resourceName: "iTunes_icon")
        case .spotify: return #imageLiteral(resourceName: "spotify_icon")
        case .vox: return #imageLiteral(resourceName: "vox_icon")
        case .audirvana: return #imageLiteral(resourceName: "audirvana_icon")
        case .swinsian: return #imageLiteral(resourceName: "swinsian_icon")
        }
    }
}

/// Each of these asks the player over Apple Events and blocks until it
/// answers, which takes a while when Music is busy — syncing its library,
/// showing a dialog. From the main thread that was a beach ball, so Debug
/// builds trap on the first call from there; run them on
/// `AppController`'s Music scripting queue or the lyrics display queue.
extension MusicTrack {
    var lyrics: String? {
        #if DEBUG
        dispatchPrecondition(condition: .notOnQueue(.main))
        #endif
        guard let originalTrack = originalTrack,
              originalTrack.responds(to: Selector(("lyrics"))) else {
            return nil
        }
        return originalTrack.value(forKey: "lyrics") as? String
    }

    func setLyrics(_ lyrics: String) {
        #if DEBUG
        dispatchPrecondition(condition: .notOnQueue(.main))
        #endif
        guard let originalTrack = originalTrack,
              originalTrack.responds(to: Selector(("setLyrics:"))) else {
            return
        }
        originalTrack.setValue(lyrics, forKey: "lyrics")
    }

    var localFileURL: URL? {
        if let url = fileURL {
            return url
        }
        #if DEBUG
        dispatchPrecondition(condition: .notOnQueue(.main))
        #endif
        guard let originalTrack = originalTrack,
              originalTrack.responds(to: Selector(("location"))) else {
            return nil
        }
        return originalTrack.value(forKey: "location") as? URL
    }
}

extension NSFont {
    convenience init?(name fontName: String, size fontSize: CGFloat, fallback fallbackNames: [String]) {
        let cascadeList = fallbackNames.compactMap {
            NSFontDescriptor(name: $0, size: fontSize)
                .matchingFontDescriptor(withMandatoryKeys: [.name, .size])
        }
        let descriptor = NSFontDescriptor(fontAttributes: [.name: fontName, .cascadeList: cascadeList])
        self.init(descriptor: descriptor, size: fontSize)
    }
}

extension UserDefaults {
    var desktopLyricsFont: NSFont {
        return NSFont(
            name: self[.desktopLyricsFontName],
            size: CGFloat(self[.desktopLyricsFontSize]),
            fallback: self[.desktopLyricsFontNameFallback]
        )
            ?? NSFont.systemFont(ofSize: CGFloat(self[.desktopLyricsFontSize]))
    }

    var lyricsWindowFont: NSFont {
        return LyricsHUDWindowConfiguration.textFont(
            named: defaults[.lyricsWindowFontName],
            size: CGFloat(defaults[.lyricsWindowFontSize])
        )
    }
}

extension SettingsSnapshotReader {
    var lyricsDefaultSavingDirectory: URL {
        let userPath = String(cString: getpwuid(getuid()).pointee.pw_dir)
        return URL(fileURLWithPath: userPath).appendingPathComponent("Music/LyricsX")
    }

    /// Reading and writing must resolve the pop-up index through the same rule,
    /// so both go through `LyricsSavingLocation`.
    func lyricsSavingPath() -> (URL, security: Bool) {
        let location = LyricsSavingLocation(popUpIndex: current.general.lyricsSavingPathPopUpIndex)
        if location == .customDirectory, let path = lyricsCustomSavingPath {
            return (path, true)
        }
        return (lyricsDefaultSavingDirectory, false)
    }

    func lyricsSavingDestination(
        title: String?,
        artist: String?
    ) -> LyricsStorageDestination? {
        return LyricsStoragePolicy.destination(
            locationRawValue: current.general.lyricsSavingPathPopUpIndex,
            title: title,
            artist: artist,
            defaultDirectoryURL: lyricsDefaultSavingDirectory,
            customDirectoryURL: lyricsCustomSavingPath
        )
    }

    func lyricsPersistRewritesFileInPlace(_ fileURL: URL) -> Bool {
        return LyricsStoragePolicy.rewritesFileInPlace(
            localURL: fileURL,
            allowUnmanagedLocalWriteBack: current.general.writeBackToLyricsBesideTrack,
            defaultDirectoryURL: lyricsDefaultSavingDirectory,
            customDirectoryURL: lyricsCustomSavingPath
        )
    }

    func lyricsSecurityScopedDirectory(containing fileURL: URL) -> URL? {
        guard let directoryURL = lyricsCustomSavingPath,
              LyricsStoragePolicy.contains(fileURL, in: directoryURL) else {
            return nil
        }
        return directoryURL
    }

    /// The folder chosen for saving lyrics, resolved from its bookmark.
    ///
    /// Safe on any queue. A stale bookmark still resolves, and this read uses
    /// where it resolved to; the renewed bookmark is written on the main
    /// thread, the only place preferences are written.
    var lyricsCustomSavingPath: URL? {
        guard let bookmark = current.general.lyricsCustomSavingPathBookmark,
              let resolution = LyricsCustomSavingDirectory.resolve(bookmark: bookmark) else {
            return nil
        }
        if let renewedBookmark = resolution.renewedBookmark {
            LyricsCustomSavingDirectory.storeOnMainThread(renewedBookmark, replacing: bookmark)
        }
        return resolution.directoryURL
    }
}

/// Resolves the bookmark of the folder chosen for saving lyrics.
enum LyricsCustomSavingDirectory {
    struct Resolution {
        let directoryURL: URL
        /// A bookmark for where the folder is now, when the stored one went
        /// stale and a new one could be made; `nil` otherwise.
        let renewedBookmark: Data?
    }

    /// `nil` when the bookmark no longer resolves.
    static func resolve(bookmark: Data) -> Resolution? {
        var bookmarkDataIsStale = false
        do {
            let directoryURL = try URL(
                resolvingBookmarkData: bookmark,
                options: [.withSecurityScope],
                bookmarkDataIsStale: &bookmarkDataIsStale
            )
            // A bookmark goes stale when the directory is moved or
            // renamed, and still resolves to where it went. Dropping it
            // sent the library back to ~/Music/LyricsX without a word, so
            // the lyrics already saved were never read again.
            let renewedBookmark = bookmarkDataIsStale ? makeRenewedBookmark(for: directoryURL) : nil
            return Resolution(directoryURL: directoryURL, renewedBookmark: renewedBookmark)
        } catch {
            log(error.localizedDescription)
            return nil
        }
    }

    /// A bookmark for where the directory is now. When that fails the stale
    /// one stays: it still resolves, whereas writing `nil` would forget the
    /// directory.
    private static func makeRenewedBookmark(for directoryURL: URL) -> Data? {
        let didStartAccess = directoryURL.startAccessingSecurityScopedResource()
        defer {
            if didStartAccess {
                directoryURL.stopAccessingSecurityScopedResource()
            }
        }
        return try? directoryURL.bookmarkData(options: [.withSecurityScope])
    }

    /// Writes `renewedBookmark` into the settings on the main thread, unless
    /// the stored bookmark is no longer `staleBookmark` by then — the user
    /// chose another folder, or an earlier read already renewed it.
    static func storeOnMainThread(_ renewedBookmark: Data, replacing staleBookmark: Data) {
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                @Dependency(\.settings) var settings
                guard settings.general.lyricsCustomSavingPathBookmark == staleBookmark else {
                    return
                }
                settings.general.lyricsCustomSavingPathBookmark = renewedBookmark
            }
        }
    }
}

extension UserDefaults {
    var lyricsCustomSavingPath: URL? {
        get {
            guard let bookmark = self[.lyricsCustomSavingPathBookmark],
                  let resolution = LyricsCustomSavingDirectory.resolve(bookmark: bookmark) else {
                return nil
            }
            if let renewedBookmark = resolution.renewedBookmark {
                self[.lyricsCustomSavingPathBookmark] = renewedBookmark
            }
            return resolution.directoryURL
        }
        set {
            self[.lyricsCustomSavingPathBookmark] = try? newValue?.bookmarkData(options: [.withSecurityScope])
        }
    }
}

extension Lyrics {
    func associateWithTrack(_ track: MusicTrack) {
        metadata.title = track.title
        metadata.artist = track.artist
    }

    /// The file `persist()` writes these lyrics to: their own file when that
    /// is rewritten in place, the library file for their title and artist
    /// otherwise — including lyrics embedded in a track, and lyrics read from
    /// beside it while write-back is off, which the lookup then never reads
    /// back from there.
    var persistDestination: LyricsStorageDestination? {
        @Dependency(\.settingsSnapshot) var settingsSnapshot
        return LyricsStoragePolicy.persistDestination(
            localURL: metadata.localURL,
            allowUnmanagedLocalWriteBack: settingsSnapshot.current.general.writeBackToLyricsBesideTrack,
            defaultDirectoryURL: settingsSnapshot.lyricsDefaultSavingDirectory,
            customDirectoryURL: settingsSnapshot.lyricsCustomSavingPath,
            libraryDestination: settingsSnapshot.lyricsSavingDestination(
                title: metadata.title,
                artist: metadata.artist
            )
        )
    }

    @discardableResult
    func persist() -> Bool {
        // Lyrics are written on the lyrics display queue only, where
        // `AppController.currentLyrics` changes; a write from any other queue
        // can race one from there over the same file and metadata. There is no
        // test target for the app to keep a regression test in, so Debug builds
        // trap on the first call from the wrong queue instead (see
        // ReviewDecisions.md).
        #if DEBUG
        dispatchPrecondition(condition: .onQueue(.lyricsDisplay))
        #endif
        guard let destination = persistDestination else {
            return false
        }

        let securityURL = destination.securityScopedDirectoryURL
        if let securityURL {
            guard securityURL.startAccessingSecurityScopedResource() else {
                return false
            }
        }
        defer {
            if let securityURL {
                securityURL.stopAccessingSecurityScopedResource()
            }
        }

        let fileURL = destination.fileURL
        let directoryURL = fileURL.deletingLastPathComponent()
        let fileManager = FileManager.default

        do {
            var isDir: ObjCBool = false
            if fileManager.fileExists(atPath: directoryURL.path, isDirectory: &isDir) {
                guard isDir.boolValue else {
                    return false
                }
            } else {
                try fileManager.createDirectory(at: directoryURL, withIntermediateDirectories: true, attributes: nil)
            }

            try Data(description.utf8).write(to: fileURL, options: .atomic)
            metadata.localURL = fileURL
            metadata.needsPersist = false
            return true
        } catch {
            log(error.localizedDescription)
            return false
        }
    }
}

extension NSPredicate {
    fileprivate static var lyricsPredicate: NSPredicate {
        _ = NSPredicate.observer
        return _lyricsPredicate
    }

    private static var _lyricsPredicate: NSPredicate!

    private static let observer = defaults.observe(.lyricsFilterKeys, options: [.new, .initial]) { _, change in
        let predicates = change.newValue.compactMap { (key: String) -> NSPredicate? in
            let isRegex = key.hasPrefix("/")
            let pattern = isRegex ? String(key.dropFirst()) : key
            let options: NSRegularExpression.Options = isRegex ? [] : [.ignoreMetacharacters]
            guard let regex = try? Regex(pattern, options: options) else { return nil }
            return NSPredicate { object, _ in
                guard let object = object as? LyricsLine else { return false }
                return !regex.isMatch(object.content)
            }
        }
        _lyricsPredicate = NSCompoundPredicate(andPredicateWithSubpredicates: predicates)
    }
}

extension Lyrics {
    /// Hides the lines that match the Filter pane's keywords, unless its
    /// "Enable lyrics filter" switch is off. The check went missing in 2017
    /// (`f4bad0b5`), which left the switch doing nothing.
    func filtrate() {
        @Dependency(\.settingsSnapshot) var settingsSnapshot
        guard settingsSnapshot.current.filter.lyricsFilterEnabled else {
            return
        }
        filtrate(isIncluded: NSPredicate.lyricsPredicate)
    }
}

extension Lyrics {
    /// The lyrics' own offset, plus the global one, plus the one set for the
    /// player and output device playing now — all in milliseconds, a
    /// positive offset showing the lyrics earlier.
    var adjustedOffset: Int {
        @Dependency(\.settingsSnapshot) var settingsSnapshot
        return offset + settingsSnapshot.current.general.globalLyricsOffset + PlaybackRouteLyricsOffsetController.shared.currentRouteOffset
    }

    var adjustedTimeDelay: TimeInterval {
        return TimeInterval(adjustedOffset) / 1000
    }
}

extension NSImage {
    func scaled(to size: NSSize) -> NSImage {
        return NSImage(size: size, flipped: false) { rect in
            let srcRect = NSRect(origin: .zero, size: self.size)
            self.draw(in: rect, from: srcRect, operation: .copy, fraction: 1)
            return true
        }
    }
}
