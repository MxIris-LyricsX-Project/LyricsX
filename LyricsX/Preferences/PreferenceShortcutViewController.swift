import AppKit
import KeyboardShortcuts

class PreferenceShortcutViewController: PreferenceViewController {
    @IBOutlet private var toggleMenuBarLyricsRecorderContainer: NSView!
    @IBOutlet private var toggleKaraokeLyricsRecorderContainer: NSView!
    @IBOutlet private var showLyricsWindowRecorderContainer: NSView!
    @IBOutlet private var increaseOffsetRecorderContainer: NSView!
    @IBOutlet private var decreaseOffsetRecorderContainer: NSView!
    @IBOutlet private var writeToiTunesRecorderContainer: NSView!
    @IBOutlet private var searchLyricsRecorderContainer: NSView!
    @IBOutlet private var nextLyricsCandidateRecorderContainer: NSView!
    @IBOutlet private var wrongLyricsRecorderContainer: NSView!
    @IBOutlet private var togglePreferencesRecorderContainer: NSView!

    override func viewDidLoad() {
        super.viewDidLoad()
        // `RecorderCocoa` cannot be instantiated from a storyboard — its
        // `init?(coder:)` is unavailable — so Interface Builder holds an empty
        // container per row and the recorder is inserted here.
        let shortcutNamesByContainer: [(container: NSView, shortcutName: KeyboardShortcuts.Name)] = [
            (toggleMenuBarLyricsRecorderContainer, .toggleMenuBarLyrics),
            (toggleKaraokeLyricsRecorderContainer, .toggleKaraokeLyrics),
            (showLyricsWindowRecorderContainer, .showLyricsWindow),
            (increaseOffsetRecorderContainer, .increaseOffset),
            (decreaseOffsetRecorderContainer, .decreaseOffset),
            (writeToiTunesRecorderContainer, .writeToiTunes),
            (searchLyricsRecorderContainer, .searchLyrics),
            (nextLyricsCandidateRecorderContainer, .nextLyricsCandidate),
            (wrongLyricsRecorderContainer, .wrongLyrics),
            (togglePreferencesRecorderContainer, .togglePreferences),
        ]
        for (container, shortcutName) in shortcutNamesByContainer {
            install(KeyboardShortcuts.RecorderCocoa(for: shortcutName), in: container)
        }
    }

    /// Pins the recorder to all four edges of its container. The container's
    /// height constraint exists only in Interface Builder (it is removed at
    /// build time), so at run time the container takes the recorder's own
    /// height, whatever the system draws a search field at; these constraints
    /// are what give the container that height and the recorder its place.
    private func install(_ recorder: KeyboardShortcuts.RecorderCocoa, in container: NSView) {
        recorder.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(recorder)
        NSLayoutConstraint.activate([
            recorder.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            recorder.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            recorder.topAnchor.constraint(equalTo: container.topAnchor),
            recorder.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
    }
}
