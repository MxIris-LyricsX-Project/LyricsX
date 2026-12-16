import AppKit
import LyricsXSettings
import SwiftUI
import UIFoundationSettingsUI

/// The colour of the menu bar lyrics' karaoke progress, and a button that
/// goes back to the accent colour.
///
/// Which of the two can be used, and what "Use Accent Color" does, are
/// `MenuBarKaraokeProgressPolicy`'s; the colour picker goes through
/// `Binding<ArchivedColor?>.color(fallback:)`, which shows the accent colour
/// while none is picked. Both are tested in `LyricsXSettingsTests`. The label
/// is the layout's, and is dimmed with the colour picker.
struct MenuBarKaraokeColorRow<Label: View>: View {
    @Setting(\.menuBar)
    private var menuBar

    private let label: Label

    init(@ViewBuilder label: () -> Label) {
        self.label = label()
    }

    var body: some View {
        let karaokeProgressControlStates = MenuBarKaraokeProgressPolicy.controlStates(
            for: menuBar,
            isAvailable: MenuBarKaraokeProgressPolicy.isAvailableOnThisSystem
        )
        LabeledContent {
            HStack {
                ColorPicker(
                    "Karaoke progress color",
                    selection: $menuBar.menuBarKaraokeProgressColor.color(fallback: .controlAccentColor),
                    supportsOpacity: false
                )
                .labelsHidden()
                Button("Use Accent Color", action: useAccentColor)
                    .disabled(!karaokeProgressControlStates.isUseAccentColorEnabled)
            }
        } label: {
            label
        }
        .disabled(!karaokeProgressControlStates.isColorPickerEnabled)
    }

    private func useAccentColor() {
        var editedMenuBar = menuBar
        MenuBarKaraokeProgressPolicy.useAccentColor(in: &editedMenuBar)
        menuBar = editedMenuBar
    }
}
