import AppKit
import Testing
@testable import LyricsXFoundation

struct LyricsFilePromiseProviderTests {
    private static let lyricsText = "[ti:干物女]\n[ar:白允y]\n[00:12.34]那年这大街上阳光普照\n"

    private func makeProvider() -> LyricsFilePromiseProvider {
        // Not the app's org.lyricsx.lrcx: the test process has no Info.plist
        // exporting it, and the provider throws for a type that does not
        // conform to public.data.
        LyricsFilePromiseProvider(fileName: "干物女 - 白允y.lrcx", contents: Self.lyricsText, fileType: "public.utf8-plain-text")
    }

    private func write(_ provider: LyricsFilePromiseProvider, to url: URL) async -> Error? {
        await withCheckedContinuation { continuation in
            provider.filePromiseProvider(provider, writePromiseTo: url) { error in
                continuation.resume(returning: error)
            }
        }
    }

    /// Which name that is comes from `LyricsStoragePolicy.draggedResultFileName`,
    /// covered in `LyricsStoragePolicyTests`.
    @Test func theDroppedFileTakesTheNameItWasGiven() {
        let provider = makeProvider()

        #expect(provider.filePromiseProvider(provider, fileNameForType: provider.fileType) == "干物女 - 白允y.lrcx")
    }

    @Test func thePasteboardIsPromisedAFileAfterTheText() {
        let provider = makeProvider()
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }

        let writableTypes = provider.writableTypes(for: pasteboard)
        let promiseTypes = NSFilePromiseProvider(fileType: "public.utf8-plain-text", delegate: provider).writableTypes(for: pasteboard)

        #expect(writableTypes.first == .string)
        #expect(!promiseTypes.isEmpty)
        #expect(Set(promiseTypes).isSubset(of: Set(writableTypes)))
    }

    @Test func droppingOnAFolderWritesTheLRCText() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("LyricsFilePromiseProviderTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let fileURL = directory.appendingPathComponent("干物女 - 白允y.lrcx")

        let error = await write(makeProvider(), to: fileURL)

        #expect(error == nil)
        #expect(try String(contentsOf: fileURL, encoding: .utf8) == Self.lyricsText)
    }

    @Test func droppingOnATextEditorGivesTheLRCText() {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }

        // Through the pasteboard, as a drag writes it.
        #expect(pasteboard.writeObjects([makeProvider()]))
        #expect(pasteboard.string(forType: .string) == Self.lyricsText)
    }

    @Test func aFailedWriteHandsTheErrorBack() async {
        let unreachableURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("LyricsFilePromiseProviderTests-missing-\(UUID().uuidString)")
            .appendingPathComponent("干物女 - 白允y.lrcx")

        let error = await write(makeProvider(), to: unreachableURL)

        #expect(error != nil)
    }
}
