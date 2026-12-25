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

    /// Saves the lyrics to `persistDestination` and announces the save
    /// (`LyricsSaveEvents`). A file beside the track gets the offset in its
    /// line times, where every player sees it, instead of an `[offset:]` tag.
    ///
    /// Writes nothing and returns `false` when that would undo the user's work:
    /// the file these lyrics came from was changed outside LyricsX, or lyrics
    /// nobody picked would replace ones the user typed (`LyricsFileRevisions`).
    ///
    /// - Parameter isHandPick: The user is picking these lyrics for the track
    ///   right now, so they replace whatever the file says.
    @discardableResult
    func persist(asHandPick isHandPick: Bool = false) -> Bool {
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

        guard isHandPick || LyricsFileRevisions.allowsSaving(self, to: fileURL) else {
            return false
        }

        do {
            var isDir: ObjCBool = false
            if fileManager.fileExists(atPath: directoryURL.path, isDirectory: &isDir) {
                guard isDir.boolValue else {
                    return false
                }
            } else {
                try fileManager.createDirectory(at: directoryURL, withIntermediateDirectories: true, attributes: nil)
            }

            @Dependency(\.settingsSnapshot) var settingsSnapshot
            let putsOffsetInLineTimes = LyricsStoragePolicy.putsOffsetInLineTimes(
                savingTo: fileURL,
                readFrom: metadata.localURL,
                defaultDirectoryURL: settingsSnapshot.lyricsDefaultSavingDirectory,
                customDirectoryURL: settingsSnapshot.lyricsCustomSavingPath
            )
            // Lyrics that cannot be shifted without mixing up lines keep the tag.
            let contents = (putsOffsetInLineTimes ? withOffsetInLineTimes : nil)?.description ?? description
            try Data(contents.utf8).write(to: fileURL, options: .atomic)
            metadata.localURL = fileURL
            metadata.localFileFingerprint = StableFingerprint.hexadecimal(of: contents)
            metadata.needsPersist = false
            LyricsFileRevisions.noteWrite(of: contents, to: fileURL)
            LyricsSaveEvents.didSave.send(.init(lyrics: self, fileURL: fileURL, contents: contents))
            return true
        } catch {
            log(error.localizedDescription)
            return false
        }
    }
}

public extension Lyrics {
    /// Makes the file the user is about to type a track's first lyrics into and
    /// returns it; a file that is there already is returned as it is.
    ///
    /// The new file opens with the mark already on its first line, so lyrics
    /// typed underneath count as the user's own choice.
    static func prepareNewFileForEditing(at destination: LyricsStorageDestination) throws -> URL {
        let initialContents = userPickMarkLine(origin: .edit)
        let fileURL = try LyricsStoragePolicy.prepareEmptyFile(at: destination, initialContents: initialContents)
        // Lyrics pasted over everything in the file take the mark along, and
        // are the user's because they are not what LyricsX wrote.
        if (try? String(contentsOf: fileURL, encoding: .utf8)) == initialContents {
            LyricsFileRevisions.noteWrite(of: initialContents, to: fileURL)
        }
        return fileURL
    }

    /// Gets these lyrics' file ready for the user to edit in another app and
    /// returns it, or `nil` when they have none. Call it on
    /// `DispatchQueue.lyricsDisplay`, where lyrics are saved.
    ///
    /// The mark has to be in the file before the editor gets it: the saving is
    /// done by the user in another app from here on, and LyricsX never sees the
    /// result to mark it afterwards.
    ///
    /// Only when the write lands on the file about to be opened, though. Lyrics
    /// that came from beside the track are read-only by default, so persisting
    /// them produces a library copy — and the user would then be editing a file
    /// the lookup never reaches, since the beside-track original still wins.
    /// Those files are not the "ignore saved lyrics" switch's business anyway,
    /// so leaving them unmarked costs nothing.
    ///
    /// A search result does not go over lyrics the user has typed already: their
    /// file is returned as it is, and the result stays unmarked, or its next
    /// save would count as the user's pick.
    func prepareForEditing() -> URL? {
        @Dependency(\.settingsSnapshot) var settingsSnapshot
        if let localURL = metadata.localURL {
            if settingsSnapshot.lyricsPersistRewritesFileInPlace(localURL) {
                markAsUserPicked(origin: .edit)
                metadata.needsPersist = true
                persist()
            }
            return localURL
        }
        if let fileURL = persistDestination?.fileURL, LyricsFileRevisions.holdsWorkOfTheUser(at: fileURL) {
            return fileURL
        }
        guard metadata.needsPersist else { return nil }
        // Never written anywhere yet, so this creates the library file and the
        // mark rides along with it.
        markAsUserPicked(origin: .edit)
        persist()
        return metadata.localURL
    }
}

private enum LyricsFilterPredicateCache {
    private static let lock = NSLock()
    private static var cachedKeys: [String]?
    private static var cachedPredicate: NSPredicate = NSCompoundPredicate(andPredicateWithSubpredicates: [])

    static func predicate(for filterKeys: [String]) -> NSPredicate {
        lock.lock()
        defer { lock.unlock() }
        if cachedKeys == filterKeys {
            return cachedPredicate
        }
        let predicates = filterKeys.compactMap { (key: String) -> NSPredicate? in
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
        let compound = NSCompoundPredicate(andPredicateWithSubpredicates: predicates)
        cachedKeys = filterKeys
        cachedPredicate = compound
        return compound
    }
}

public extension Lyrics {
    /// Hides the lines that match the Filter pane's keywords, unless its
    /// "Enable lyrics filter" switch is off.
    func filtrate() {
        @Dependency(\.settingsSnapshot) var settingsSnapshot
        let filterSettings = settingsSnapshot.current.filter
        guard filterSettings.lyricsFilterEnabled else {
            return
        }
        filtrate(isIncluded: LyricsFilterPredicateCache.predicate(for: filterSettings.lyricsFilterKeys))
    }
}
