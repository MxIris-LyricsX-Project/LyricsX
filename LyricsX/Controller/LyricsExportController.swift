import AppKit
import LyricsAppCore
import LyricsFoundation
import LyricsUtilities

/// The status menu's "Export as .lrc/.lrcx Beside Track": asks before a file
/// beside the track is replaced, and says when an export cannot be made or
/// fails. What is exported, and to which file, is
/// `LyricsPlaybackCoordinator`'s business.
final class LyricsExportController {
    @Dependency(\.lyricsPlayback) private var lyricsPlayback

    /// Whether the menu items are enabled; safe on the main thread.
    var canExport: Bool {
        lyricsPlayback.canExportLyricsBesideTrack
    }

    func export(as format: LyricsBesideTrackExport.Format) {
        lyricsPlayback.prepareLyricsBesideTrackExport(format: format) { [weak self] preparation in
            guard let self else { return }
            switch preparation {
            case .ready(let request):
                guard request.plan.replacesExistingFile else {
                    self.export(request)
                    return
                }
                self.confirmReplacing(request.plan.fileURL) {
                    self.export(request)
                }
            case .trackHasNoFile:
                Self.showAlert(
                    message: NSLocalizedString("The lyrics can’t be exported", comment: "Beside-track lyrics export failure title"),
                    information: NSLocalizedString(
                        "The playing track has no file on this Mac.",
                        comment: "Beside-track lyrics export failure: no file for the playing track"
                    )
                )
            case .nothingToExport:
                // The menu items are disabled then; the track ended as the
                // menu was used.
                break
            }
        }
    }

    private func confirmReplacing(_ fileURL: URL, then replace: @escaping () -> Void) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = String(
            format: NSLocalizedString("Replace “%@”?", comment: "Beside-track lyrics export confirmation title. %@ is the file name."),
            fileURL.lastPathComponent
        )
        alert.informativeText = NSLocalizedString(
            "A file with this name is already beside the track. Writing the lyrics replaces it.",
            comment: "Beside-track lyrics export confirmation: an existing file is replaced"
        )
        alert.addButton(withTitle: NSLocalizedString("Replace", comment: "Beside-track lyrics export confirmation button"))
        alert.addButton(withTitle: NSLocalizedString("Cancel", comment: "Cancel button"))
        Self.run(alert) { response in
            if response == .alertFirstButtonReturn {
                replace()
            }
        }
    }

    /// Writes `request`. One that replaces a file gets here only after the
    /// user agreed to that.
    private func export(_ request: LyricsBesideTrackExportRequest) {
        lyricsPlayback.exportLyricsBesideTrack(
            request,
            replacingExistingFile: request.plan.replacesExistingFile
        ) { result in
            if case .failure(let error) = result {
                Self.run(NSAlert(error: error))
            }
        }
    }

    private static func showAlert(message: String, information: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = message
        alert.informativeText = information
        run(alert)
    }

    /// Runs `alert` from the run loop, not from the main queue block that asks
    /// for it: the main queue runs nothing else until that block returns, so
    /// the menu bar lyrics and the lyrics windows would stand still for as
    /// long as the alert is open.
    private static func run(_ alert: NSAlert, completion: @escaping (NSApplication.ModalResponse) -> Void = { _ in }) {
        RunLoop.main.perform {
            NSApp.activate(ignoringOtherApps: true)
            completion(alert.runModal())
        }
    }
}
