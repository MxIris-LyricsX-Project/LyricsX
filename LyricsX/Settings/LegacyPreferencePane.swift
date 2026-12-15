import AppKit
import SwiftUI
import UIFoundationSettingsUI

/// One pane of the old preferences window, shown as a page of the settings
/// window until SwiftUI pages hold everything it has.
///
/// Only the feature branch that rewrites the settings window in SwiftUI
/// (proposal 0006) has it; the step that deletes `Preferences.storyboard`
/// deletes this too.
struct LegacyPreferencePane: NSViewControllerRepresentable {
    enum Pane: CaseIterable {
        case general
        case display
        case shortcut
        case source
        case filter
        case lab

        /// The page this pane stands in for, and whose identifier it uses
        /// until that page is written.
        var pageIdentifier: SettingsPageIdentifier {
            switch self {
            case .general: .general
            case .display: .desktopLyrics
            case .shortcut: .shortcuts
            case .source: .lyricsSources
            case .filter: .filter
            case .lab: .lab
            }
        }

        /// The pane's scene in `Preferences.storyboard`.
        var storyboardIdentifier: String {
            switch self {
            case .general: "PreferenceGeneralViewController"
            case .display: "PreferenceDisplayViewController"
            case .shortcut: "PreferenceShortcutViewController"
            case .source: "PreferenceSourceViewController"
            case .filter: "PreferenceFilterViewController"
            case .lab: "PreferenceLabViewController"
            }
        }

        /// The tab label the old window showed, in the app's language: the
        /// storyboard's own string table already translates it.
        var title: String {
            let (objectIdentifier, englishTitle) = switch self {
            case .general: ("GaA-xG-8SL", "General")
            case .display: ("8JF-Og-z6E", "Display")
            case .shortcut: ("1GH-DC-cpo", "Shortcut")
            case .source: ("KTZ-mJ-lpY", "Source")
            case .filter: ("lN1-gG-AVq", "Filter")
            case .lab: ("JPs-hn-m7d", "Lab")
            }
            return Bundle.main.localizedString(
                forKey: "\(objectIdentifier).title",
                value: englishTitle,
                table: "Preferences"
            )
        }

        /// The old toolbar's symbol for the pane.
        var symbolName: String {
            switch self {
            case .general: "gearshape"
            case .display: "textformat"
            case .shortcut: "keyboard"
            case .source: "list.bullet"
            case .filter: "line.3.horizontal.decrease"
            case .lab: "flask"
            }
        }

        /// The sidebar entry showing this pane.
        ///
        /// The panes are fixed-size Auto Layout views, taller than the window
        /// can be on a small screen, so they scroll.
        var settingsPage: SettingsPage {
            SettingsPage(title, id: pageIdentifier.rawValue, symbol: symbolName) {
                ScrollView(.vertical) {
                    LegacyPreferencePane(pane: self)
                        .frame(maxWidth: .infinity)
                }
            }
        }
    }

    let pane: Pane

    func makeNSViewController(context: Context) -> NSViewController {
        let storyboard = NSStoryboard(name: "Preferences", bundle: .main)
        guard let viewController = storyboard.instantiateController(
            withIdentifier: pane.storyboardIdentifier
        ) as? NSViewController else {
            preconditionFailure("Preferences.storyboard has no view controller named \(pane.storyboardIdentifier)")
        }
        return viewController
    }

    func updateNSViewController(_ nsViewController: NSViewController, context: Context) {}

    /// The pane's own size: its storyboard constraints decide it, as they did
    /// in the old window, whatever the settings window offers.
    func sizeThatFits(
        _ proposal: ProposedViewSize,
        nsViewController: NSViewController,
        context: Context
    ) -> CGSize? {
        nsViewController.view.fittingSize
    }
}
