import Foundation
import LyricsFoundation
import os
import OSToolbox

/// Tells whether a lyrics file still says what LyricsX read from it or wrote
/// into it, so that a save does not undo what the user, or a sync service, has
/// done to it since.
///
/// Lyrics remember a fingerprint of the text they were read from or saved as
/// (`Lyrics.Metadata.localFileFingerprint`). That alone is not enough: the user can go
/// back to lyrics whose file LyricsX has since written other lyrics into. So
/// the last text LyricsX wrote into each file counts as its own too. Reading a
/// file does not: the Local Lyrics menu reads an edited file while the lyrics
/// from before the edit are still on screen.
@Loggable(subsystem: "com.JH.LyricsX.LyricsLibrary", category: "LyricsFileRevisions")
enum LyricsFileRevisions {
    private static let lastWrittenFingerprints = OSAllocatedUnfairLock(initialState: [URL: String]())

    static func noteWrite(of text: String, to fileURL: URL) {
        lastWrittenFingerprints.withLock { $0[fileURL.standardizedFileURL] = StableFingerprint.hexadecimal(of: text) }
    }

    /// Whether saving `lyrics` to `fileURL` leaves the user's own work alone.
    static func allowsSaving(_ lyrics: Lyrics, to fileURL: URL) -> Bool {
        guard !fileWasChangedElsewhere(since: lyrics) else {
            #log(.info, "Not saved: the lyrics file was changed outside LyricsX")
            return false
        }
        guard !holdsUnreadableText(at: fileURL) else {
            #log(.info, "Not saved: the lyrics file holds text LyricsX cannot read")
            return false
        }
        // Lyrics the user has picked may replace these; the search's may not.
        guard lyrics.metadata.localURL == fileURL || lyrics.isUserPicked || !holdsWorkOfTheUser(at: fileURL) else {
            #log(.info, "Not saved: the lyrics file holds lyrics the user wrote")
            return false
        }
        return true
    }

    /// Whether someone else has changed the file `lyrics` were read from or
    /// last saved to. A file that is gone was not changed, and can be written
    /// again.
    static func fileWasChangedElsewhere(since lyrics: Lyrics) -> Bool {
        guard let fileURL = lyrics.metadata.localURL,
              let knownFingerprint = lyrics.metadata.localFileFingerprint,
              FileManager.default.fileExists(atPath: fileURL.path) else {
            return false
        }
        // TextEdit can save in another encoding, which is a change as well.
        guard let text = try? String(contentsOf: fileURL, encoding: .utf8) else {
            return true
        }
        let fingerprint = StableFingerprint.hexadecimal(of: text)
        return fingerprint != knownFingerprint
            && fingerprint != lastWrittenFingerprints.withLock { $0[fileURL.standardizedFileURL] }
    }

    /// Whether `fileURL` holds lyrics nothing else has a copy of: typed into
    /// the file "Edit Lyrics" made for a track without any, or changed since
    /// LyricsX saved the file.
    static func holdsWorkOfTheUser(at fileURL: URL) -> Bool {
        if holdsUnreadableText(at: fileURL) {
            return true
        }
        guard let text = try? String(contentsOf: fileURL, encoding: .utf8), !linesBesidesTheMark(in: text).isEmpty else {
            return false
        }
        if let lastWrittenFingerprint = lastWrittenFingerprints.withLock({ $0[fileURL.standardizedFileURL] }),
           lastWrittenFingerprint != StableFingerprint.hexadecimal(of: text) {
            return true
        }
        return Lyrics(text)?.idTags[.userPick] == LyricsUserPickOrigin.edit.rawValue
    }

    /// Whether `fileURL` holds text that does not read as lyrics, such as lyrics
    /// typed without times. LyricsX only writes files it can read, so the text
    /// is the user's, mark or no mark. It cannot go on screen or among the
    /// candidates either, so nothing could bring it back once replaced.
    static func holdsUnreadableText(at fileURL: URL) -> Bool {
        guard let data = try? Data(contentsOf: fileURL), !data.isEmpty else {
            return false
        }
        guard let text = String(data: data, encoding: .utf8) else {
            return true
        }
        return !linesBesidesTheMark(in: text).isEmpty && Lyrics(text) == nil
    }

    /// The lines of `text` without blank ones and the mark a new file starts with.
    private static func linesBesidesTheMark(in text: String) -> [String] {
        let markLine = Lyrics.userPickMarkLine(origin: .edit).trimmingCharacters(in: .newlines)
        return text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && $0 != markLine }
    }
}
