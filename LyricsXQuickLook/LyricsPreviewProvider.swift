import QuickLookUI
import LyricsQuickLook
import UniformTypeIdentifiers

/// Quick Look asks this class for the preview of a lyrics file. What the
/// preview shows and how it looks is all in `LyricsPreviewDocument`, where
/// the package tests reach it.
final class LyricsPreviewProvider: QLPreviewProvider, QLPreviewingController {
    func providePreview(for request: QLFilePreviewRequest) async throws -> QLPreviewReply {
        let document = try LyricsPreviewDocument(contentsOf: request.fileURL)
        return QLPreviewReply(
            dataOfContentType: .html,
            contentSize: CGSize(width: 480, height: 640)
        ) { reply in
            reply.stringEncoding = .utf8
            return Data(document.html.utf8)
        }
    }
}
