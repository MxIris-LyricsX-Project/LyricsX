import Foundation
@testable import LyricsAppCore
import LyricsFoundation
import MusicPlayer
import Testing

/// What "Export as .lrc/.lrcx Beside Track" writes, and that writing a file
/// replaces one only when the user agreed to.
@Suite("Exporting lyrics to a file")
struct LyricsFileExporterTests {
    private let lyricsText = """
    [offset:500]
    [00:10.000]Line
    [00:10.000][tr:zh-Hans]译文
    [00:10.000][tt]<0,0><400,2><900>
    [00:12.500]Next
    """

    /// Runs `body` with a file URL in a folder of its own, removed afterwards.
    private func withTemporaryFileURL(_ name: String = "Song.lrcx", _ body: (URL) throws -> Void) throws {
        let folderURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("LyricsFileExporterTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folderURL) }
        try body(folderURL.appendingPathComponent(name))
    }

    private func fileNames(beside fileURL: URL) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: fileURL.deletingLastPathComponent().path)
    }

    /// The same text "Write to iTunes" writes in its plain-LRC mode.
    @Test("the .lrc is plain LRC: the translation in 【】, no word timing, converted, the offset in its line times")
    func plainLRCContent() throws {
        let lyrics = try #require(Lyrics(lyricsText))
        let content = LyricsFileExporter.content(of: lyrics, as: .lrc, convertChineseText: { $0.uppercased() })
        #expect(content == "[00:09.500]LINE【译文】\n[00:12.000]NEXT")
    }

    /// Inline word times (`[tt]`) are relative to their line, so they move
    /// with it and the offset still goes into the line times.
    @Test("the .lrcx keeps translations and word timing, with the offset in its line times")
    func lrcxContentKeepsEverything() throws {
        let lyrics = try #require(Lyrics(lyricsText))
        let content = LyricsFileExporter.content(of: lyrics, as: .lrcx, convertChineseText: { $0.uppercased() })
        let written = try #require(Lyrics(content))
        #expect(written.idTags[.offset] == nil)
        #expect(written.lines.map(\.position) == [9.5, 12])
        #expect(written.lines[0].attachments.translation() == "译文")
        #expect(written.lines[0].attachments[.timetag] == lyrics.lines[0].attachments[.timetag])
        // The source text, not converted.
        #expect(written.lines[0].content == "Line")
    }

    @Test("exporting leaves the lyrics as they were")
    func exportDoesNotTouchTheLyrics() throws {
        let lyrics = try #require(Lyrics(lyricsText))
        let libraryURL = URL(fileURLWithPath: "/Users/someone/Music/LyricsX/Song - Artist.lrcx")
        lyrics.metadata.localURL = libraryURL
        lyrics.metadata.needsPersist = true
        let positions = lyrics.lines.map(\.position)

        for format in [LyricsBesideTrackExport.Format.lrc, .lrcx] {
            try withTemporaryFileURL("Song.\(format.pathExtension)") { fileURL in
                let content = LyricsFileExporter.content(of: lyrics, as: format, convertChineseText: { $0 })
                try LyricsFileExporter.write(content, to: fileURL, replacingExistingFile: false)
            }
        }
        #expect(lyrics.metadata.localURL == libraryURL)
        #expect(lyrics.metadata.needsPersist)
        #expect(lyrics.offset == 500)
        #expect(lyrics.lines.map(\.position) == positions)
    }

    @Test("a new file is written, with nothing left beside it")
    func writesANewFile() throws {
        try withTemporaryFileURL { fileURL in
            try LyricsFileExporter.write("new", to: fileURL, replacingExistingFile: false)
            #expect(try String(contentsOf: fileURL, encoding: .utf8) == "new")
            #expect(try fileNames(beside: fileURL) == ["Song.lrcx"])
        }
    }

    /// The file was not there when the user was asked, so nobody agreed to
    /// replace it.
    @Test("a file that turned up after the check is not replaced, with nothing left beside it")
    func fileThatTurnedUpIsNotReplaced() throws {
        try withTemporaryFileURL { fileURL in
            try "someone else's".write(to: fileURL, atomically: true, encoding: .utf8)
            let error = #expect(throws: CocoaError.self) {
                try LyricsFileExporter.write("new", to: fileURL, replacingExistingFile: false)
            }
            #expect(error?.code == .fileWriteFileExists)
            #expect(try String(contentsOf: fileURL, encoding: .utf8) == "someone else's")
            #expect(try fileNames(beside: fileURL) == ["Song.lrcx"])
        }
    }

    /// Red on `FileManager.moveItem`, which let both writers succeed.
    @Test("of two writers creating the same file at once, one succeeds and its text stays")
    func onlyOneOfTwoWritersCreatesTheFile() throws {
        for _ in 0 ..< 50 {
            try withTemporaryFileURL { fileURL in
                let lock = NSLock()
                var writtenTexts: [String] = []
                var errors: [any Error] = []
                DispatchQueue.concurrentPerform(iterations: 2) { index in
                    let text = "writer \(index)"
                    do {
                        try LyricsFileExporter.write(text, to: fileURL, replacingExistingFile: false)
                        lock.withLock { writtenTexts.append(text) }
                    } catch {
                        lock.withLock { errors.append(error) }
                    }
                }
                #expect(writtenTexts.count == 1)
                #expect(errors.map { ($0 as? CocoaError)?.code } == [.fileWriteFileExists])
                let content = try String(contentsOf: fileURL, encoding: .utf8)
                #expect(content == writtenTexts.first)
            }
        }
    }

    @Test("a file the user agreed to replace is replaced")
    func agreedReplacementReplaces() throws {
        try withTemporaryFileURL { fileURL in
            try "old".write(to: fileURL, atomically: true, encoding: .utf8)
            try LyricsFileExporter.write("new", to: fileURL, replacingExistingFile: true)
            #expect(try String(contentsOf: fileURL, encoding: .utf8) == "new")
        }
    }

    /// Vox's track URL is passed on without a check that it names a file.
    @Test("only a file URL counts as the track's file")
    func onlyFileURLsCount() throws {
        let writer = MusicLyricsWriter()
        func track(_ fileURL: URL?) -> MusicTrack {
            MusicTrack(id: "track", title: nil, album: nil, artist: nil, fileURL: fileURL)
        }
        let fileURL = URL(fileURLWithPath: "/Users/someone/Music/Song.mp3")
        #expect(writer.localFileURL(of: track(fileURL)) == fileURL)
        let webURL = try #require(URL(string: "https://example.com/Song.mp3"))
        #expect(writer.localFileURL(of: track(webURL)) == nil)
    }
}
