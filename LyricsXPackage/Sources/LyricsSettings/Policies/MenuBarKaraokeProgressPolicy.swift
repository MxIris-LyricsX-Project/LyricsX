import Foundation

/// Which of the Menu Bar page's karaoke progress controls can be used.
public struct MenuBarKaraokeProgressControlStates: Equatable, Sendable {
    /// The switch that shows the progress in the menu bar's lyric line.
    public var isProgressToggleEnabled: Bool
    /// The colour picker for the progress.
    public var isColorPickerEnabled: Bool
    /// "Use Accent Color", which goes back from a picked colour to the
    /// system accent colour.
    public var isUseAccentColorEnabled: Bool

    public init(isProgressToggleEnabled: Bool, isColorPickerEnabled: Bool, isUseAccentColorEnabled: Bool) {
        self.isProgressToggleEnabled = isProgressToggleEnabled
        self.isColorPickerEnabled = isColorPickerEnabled
        self.isUseAccentColorEnabled = isUseAccentColorEnabled
    }
}

/// The rules of the Menu Bar page's karaoke progress row: the switch
/// (`Settings.MenuBar.menuBarKaraokeProgressEnabled`) and its colour
/// (`menuBarKaraokeProgressColor`, `nil` for the system accent colour).
public enum MenuBarKaraokeProgressPolicy {
    /// Whether this system can draw the progress. Before macOS 26 the menu
    /// bar's lyric line is MarqueeLabel's text field, which draws none.
    public static var isAvailableOnThisSystem: Bool {
        if #available(macOS 26, *) {
            true
        } else {
            false
        }
    }

    /// What can be used, given the stored settings and whether the system
    /// draws the progress at all (`isAvailableOnThisSystem`, passed in so
    /// that both sides of the gate can be tested on one system).
    ///
    /// Below macOS 26 nothing in the row can be used. From macOS 26 the colour
    /// belongs to the switch, so it can be picked only while the switch is
    /// on, and "Use Accent Color" only does something while a colour is
    /// picked.
    public static func controlStates(
        for menuBar: Settings.MenuBar,
        isAvailable: Bool
    ) -> MenuBarKaraokeProgressControlStates {
        let isColorPickerEnabled = isAvailable && menuBar.menuBarKaraokeProgressEnabled
        return MenuBarKaraokeProgressControlStates(
            isProgressToggleEnabled: isAvailable,
            isColorPickerEnabled: isColorPickerEnabled,
            isUseAccentColorEnabled: isColorPickerEnabled && menuBar.menuBarKaraokeProgressColor != nil
        )
    }

    /// Goes back to the system accent colour: forgets the picked colour.
    public static func useAccentColor(in menuBar: inout Settings.MenuBar) {
        menuBar.menuBarKaraokeProgressColor = nil
    }
}
