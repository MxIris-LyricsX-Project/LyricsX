import LyricsXFoundation
import SwiftUI
import Translation

/// Asks the system to download the languages a pair needs, through the
/// system's own confirmation sheet on the window that
/// `SystemTranslationLanguageDownloaderView` sits in.
///
/// The session system translation runs in the background cannot do this:
/// one made with `init(installedSource:target:)` reports
/// `canRequestDownloads == false` and fails with `notInstalled`. The only
/// public way to put up the download prompt is a SwiftUI view's
/// `translationTask`, whose session the framework attaches to that view's
/// window — so the Translation settings page keeps an invisible
/// `SystemTranslationLanguageDownloaderView` in its view tree for as long as
/// it is open, and this hands it the pair to prepare.
@available(macOS 26.0, *)
@MainActor
@Observable
final class SystemTranslationLanguageDownloader {
    /// What the view's `translationTask` prepares; a new value, or one
    /// invalidated, runs the task again.
    fileprivate var configuration: TranslationSession.Configuration?

    @ObservationIgnored
    private var completion: ((Error?) -> Void)?

    /// Prompts for `pair`'s languages and calls `completion` once they are
    /// installed (`nil`) or the prompt failed or was dismissed (the error).
    ///
    /// Nothing happens unless a `SystemTranslationLanguageDownloaderView`
    /// showing this downloader is in a window.
    func requestDownload(of pair: SystemTranslationLanguagePair, completion: @escaping (Error?) -> Void) {
        self.completion = completion
        let source = Locale.Language(identifier: pair.sourceLanguage)
        let target = Locale.Language(identifier: pair.targetLanguage)
        if configuration?.source == source, configuration?.target == target {
            // The same pair again, after a prompt that was dismissed: the task
            // only reruns for a configuration that changed, and invalidating
            // is how a configuration changes without changing its languages.
            configuration?.invalidate()
        } else if #available(macOS 26.4, *) {
            // The strategy translation runs with, so the prompt offers the
            // models that strategy uses.
            configuration = TranslationSession.Configuration(
                source: source,
                target: target,
                preferredStrategy: .highFidelity
            )
        } else {
            configuration = TranslationSession.Configuration(source: source, target: target)
        }
    }

    fileprivate func finish(with error: Error?) {
        let completion = completion
        self.completion = nil
        completion?(error)
    }
}

/// The invisible view whose `translationTask` puts up the system's download
/// prompt for `downloader`. It must stay in a window for the prompt to have
/// one to appear on the moment it is asked for. It draws nothing.
@available(macOS 26.0, *)
struct SystemTranslationLanguageDownloaderView: View {
    let downloader: SystemTranslationLanguageDownloader

    var body: some View {
        Color.clear
            .frame(width: 1, height: 1)
            .accessibilityHidden(true)
            .translationTask(downloader.configuration) { session in
                do {
                    // Puts up the system's prompt when either language is
                    // missing, and returns at once when both are installed.
                    try await session.prepareTranslation()
                    downloader.finish(with: nil)
                } catch {
                    downloader.finish(with: error)
                }
            }
    }
}
