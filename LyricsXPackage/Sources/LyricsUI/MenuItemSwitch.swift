import AppKit
import Combine

/// A menu item that shows an on/off value as its checkmark and flips the
/// value when the user chooses it.
///
/// The status menu's "Enable Menu Bar Lyrics" and "Enable Karaoke Lyrics"
/// items follow their settings this way: the checkmark comes from a settings
/// snapshot publisher, so a change made anywhere else — the settings window,
/// a global shortcut — shows at once, and choosing the item calls `toggle`,
/// which writes the setting on the main thread.
///
/// The switch makes itself the item's target, which the item does not
/// retain: keep the switch for as long as the item is in a menu.
@MainActor
public final class MenuItemSwitch: NSObject {
    /// The item whose checkmark follows the value.
    public let menuItem: NSMenuItem

    private let toggle: @MainActor () -> Void

    private var stateSubscription: AnyCancellable?

    /// - Parameters:
    ///   - isOn: the value now, then each change, sent on the main thread.
    ///   - toggle: flips the value; called when the user chooses the item.
    public init(
        menuItem: NSMenuItem,
        isOn: some Publisher<Bool, Never>,
        toggle: @escaping @MainActor () -> Void
    ) {
        self.menuItem = menuItem
        self.toggle = toggle
        super.init()
        menuItem.target = self
        menuItem.action = #selector(menuItemChosen(_:))
        stateSubscription = isOn.sink { [weak menuItem] isOn in
            MainActor.assumeIsolated {
                menuItem?.state = isOn ? .on : .off
            }
        }
    }

    @objc private func menuItemChosen(_ sender: NSMenuItem) {
        toggle()
    }
}
