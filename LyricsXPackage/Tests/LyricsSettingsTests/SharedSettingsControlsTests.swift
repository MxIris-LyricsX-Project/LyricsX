import Foundation
import Testing

// Both window styles lay out the same shared controls
// (`LyricsX/Settings/Controls/`), and a control brings what it opens: the
// sheets and the folder panel belong to the controls whose buttons and menus
// open them, so a page or a classic pane that lays out the control gets them
// without presenting anything itself. The views are in the app target, so
// this reads their sources.

/// Each sheet or panel, and the control file that presents it.
private let presentations: [(presentation: String, control: String)] = [
    ("PlaybackRouteLyricsOffsetsSheet(", "LyricsX/Settings/Controls/GlobalLyricsOffsetEditor.swift"),
    ("AITranslationSettingsSheet(", "LyricsX/Settings/Controls/TranslationSettingsControls.swift"),
    ("NowPlayingApplicationsSheet(", "LyricsX/Settings/Controls/NowPlayingApplicationsButton.swift"),
    (".fileImporter(", "LyricsX/Settings/Controls/LyricsSavingLocationPicker.swift"),
]

@Test
func sharedControlsOwnTheirSheets() throws {
    var sources: [String: String] = [:]
    for path in try ApplicationSource.swiftFiles(under: "LyricsX/Settings") where !path.hasPrefix("LyricsX/Settings/Sheets/") {
        sources[path] = try ApplicationSource.text(of: path)
    }
    #expect(sources.keys.contains { $0.hasPrefix("LyricsX/Settings/Pages/") }, "the scan found no pages in \(sources.keys.sorted())")

    for (presentation, control) in presentations {
        let presenters = sources.filter { $0.value.contains(presentation) }.keys.sorted()
        #expect(presenters == [control], "\(presentation) is presented from \(presenters), not only from \(control)")
    }

    // Nothing outside the controls presents a sheet or a panel at all.
    let presentingLayouts = sources
        .filter { path, source in
            !path.hasPrefix("LyricsX/Settings/Controls/")
                && source.firstMatch(of: /\.(?:sheet|fileImporter|fileExporter|popover|alert|confirmationDialog)\(/) != nil
        }
        .keys.sorted()
    #expect(presentingLayouts.isEmpty, "presenting outside the shared controls: \(presentingLayouts)")
}
