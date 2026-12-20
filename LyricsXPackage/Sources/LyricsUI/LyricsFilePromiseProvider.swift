import AppKit
import OSToolbox

/// What a search result row puts on the pasteboard when it is dragged out:
/// a promise of a lyrics file for Finder and other folders, and the lyrics'
/// text for a text editor.
///
/// Its own delegate — `NSFilePromiseProvider.delegate` is weak, and the
/// provider is what the drag keeps alive.
@Loggable(subsystem: "com.JH.LyricsX.SearchLyrics", category: "LyricsFilePromiseProvider")
public final class LyricsFilePromiseProvider: NSFilePromiseProvider, NSFilePromiseProviderDelegate {
    public let fileName: String
    public let contents: String

    private let writingQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.qualityOfService = .userInitiated
        return queue
    }()

    /// - Parameters:
    ///   - fileName: The name the dropped file gets.
    ///   - contents: The file's text, and what a text editor receives.
    ///   - fileType: A uniform type identifier conforming to public.data —
    ///     `NSFilePromiseProvider` throws otherwise. The app passes
    ///     "org.lyricsx.lrcx", which its Info.plist exports.
    public init(fileName: String, contents: String, fileType: String) {
        self.fileName = fileName
        self.contents = contents
        super.init()
        self.fileType = fileType
        self.delegate = self
    }

    // MARK: - Pasteboard

    /// The text first, as the panel always offered it: a text view takes the
    /// first type it can read, and the file promise's would have it insert an
    /// attachment instead of the lyrics.
    override public func writableTypes(for pasteboard: NSPasteboard) -> [NSPasteboard.PasteboardType] {
        [.string] + super.writableTypes(for: pasteboard)
    }

    override public func writingOptions(forType type: NSPasteboard.PasteboardType, pasteboard: NSPasteboard) -> NSPasteboard.WritingOptions {
        guard type == .string else {
            return super.writingOptions(forType: type, pasteboard: pasteboard)
        }
        return []
    }

    override public func pasteboardPropertyList(forType type: NSPasteboard.PasteboardType) -> Any? {
        guard type == .string else {
            return super.pasteboardPropertyList(forType: type)
        }
        return contents
    }

    // MARK: - NSFilePromiseProviderDelegate

    public func filePromiseProvider(_ filePromiseProvider: NSFilePromiseProvider, fileNameForType fileType: String) -> String {
        fileName
    }

    public func filePromiseProvider(_ filePromiseProvider: NSFilePromiseProvider, writePromiseTo url: URL, completionHandler: @escaping (Error?) -> Void) {
        do {
            try contents.write(to: url, atomically: true, encoding: .utf8)
            completionHandler(nil)
        } catch {
            // The description names the file and its folder, so only the
            // error's domain and code are public.
            let bridgedError = error as NSError
            #log(.error, "Could not write the dragged lyrics (\(bridgedError.domain, privacy: .public) \(bridgedError.code, privacy: .public)): \(bridgedError.localizedDescription, privacy: .private)")
            completionHandler(error)
        }
    }

    public func operationQueue(for filePromiseProvider: NSFilePromiseProvider) -> OperationQueue {
        writingQueue
    }
}
