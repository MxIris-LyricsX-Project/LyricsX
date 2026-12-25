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
        // Lyrics the user picks may replace anything; the search's may not.
        guard lyrics.metadata.localURL == fileURL || lyrics.isUserPicked || !holdsTypedLyrics(at: fileURL) else {
            #log(.info, "Not saved: the lyrics file holds lyrics the user typed")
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

    /// Whether `fileURL` holds lyrics the user typed into the file "Edit
    /// Lyrics" made for a track without any. Nothing else has a copy of them.
    private static func holdsTypedLyrics(at fileURL: URL) -> Bool {
        guard let text = try? String(contentsOf: fileURL, encoding: .utf8) else {
            return false
        }
        let markLine = Lyrics.userPickMarkLine(origin: .edit).trimmingCharacters(in: .newlines)
        let lines = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
        return lines.contains(markLine) && lines.contains { !$0.isEmpty && $0 != markLine }
    }
}
