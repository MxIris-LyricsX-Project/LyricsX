import AppKit

/// The target of an AppKit button that a SwiftUI view wraps, which runs what
/// the latest update of the view gave it. The view keeps it as its
/// coordinator and sets `action` in `updateNSView`.
///
/// A class of its own rather than one nested in a generic view, so its
/// action method is a plain Objective-C selector.
@MainActor
final class ButtonActionTarget: NSObject {
    var action: () -> Void = {}

    @objc
    func performAction(_ sender: NSButton) {
        action()
    }
}
