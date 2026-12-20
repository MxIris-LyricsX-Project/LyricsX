import Combine
import Foundation
import LyricsFoundation
import LyricsSettings
import LyricsUtilities
import MusicPlayer

public extension MusicPlayerName {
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
}

/// Each of these asks the player over Apple Events and blocks until it
/// answers, which takes a while when Music is busy — syncing its library,
/// showing a dialog. From the main thread that was a beach ball, so Debug
/// builds trap on the first call from there; run them on the Music scripting
/// queue or the lyrics display queue.
public extension MusicTrack {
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

public extension SettingsSnapshotReader {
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
        LyricsStoragePolicy.destination(
            locationRawValue: current.general.lyricsSavingPathPopUpIndex,
            title: title,
            artist: artist,
            defaultDirectoryURL: lyricsDefaultSavingDirectory,
            customDirectoryURL: lyricsCustomSavingPath
        )
    }

    func lyricsPersistRewritesFileInPlace(_ fileURL: URL) -> Bool {
        LyricsStoragePolicy.rewritesFileInPlace(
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

    var lyricsCustomSavingPath: URL? {
        current.general.lyricsCustomSavingPathBookmark.flatMap(LyricsCustomSavingDirectory.directoryURL(resolving:))
    }
}

public extension Lyrics {
    func associateWithTrack(_ track: MusicTrack) {
        metadata.title = track.title
        metadata.artist = track.artist
    }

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

private extension NSPredicate {
    static var lyricsPredicate: NSPredicate {
        _ = NSPredicate.observer
        return _lyricsPredicate
    }

    static var _lyricsPredicate: NSPredicate!

    static let observer: AnyCancellable = {
        @Dependency(\.settingsSnapshot) var settingsSnapshot
        return settingsSnapshot.publisher(for: \.filter.lyricsFilterKeys).sink { lyricsFilterKeys in
            updateLyricsPredicate(lyricsFilterKeys: lyricsFilterKeys)
        }
    }()

    static func updateLyricsPredicate(lyricsFilterKeys: [String]) {
        let predicates = lyricsFilterKeys.compactMap { (key: String) -> NSPredicate? in
            let isRegex = key.hasPrefix("/")
            let pattern = isRegex ? String(key.dropFirst()) : key
            let options: NSRegularExpression.Options = isRegex ? [] : [.ignoreMetacharacters]
            guard let regularExpression = try? NSRegularExpression(pattern: pattern, options: options) else { return nil }
            return NSPredicate { object, _ in
                guard let line = object as? LyricsLine else { return false }
                let range = NSRange(location: 0, length: (line.content as NSString).length)
                return regularExpression.firstMatch(in: line.content, options: [], range: range) == nil
            }
        }
        _lyricsPredicate = NSCompoundPredicate(andPredicateWithSubpredicates: predicates)
    }
}

public extension Lyrics {
    /// Hides the lines that match the Filter pane's keywords, unless its
    /// "Enable lyrics filter" switch is off.
    func filtrate() {
        @Dependency(\.settingsSnapshot) var settingsSnapshot
        guard settingsSnapshot.current.filter.lyricsFilterEnabled else {
            return
        }
        filtrate(isIncluded: NSPredicate.lyricsPredicate)
    }
}
