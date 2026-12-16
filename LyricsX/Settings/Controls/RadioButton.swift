import AppKit
import SwiftUI

/// An AppKit radio button standing for one value of a selection, for layouts
/// `Picker(.radioGroup)` cannot make: the picker always draws each option's
/// circle at the leading edge of its label, so nothing can sit above the
/// circle, as the classic General pane's player icons do.
///
/// Radio buttons that share a selection act as one group: clicking one sets
/// the selection to its value, and each is on exactly while the selection
/// holds its value. AppKit's own grouping, of radio buttons that share a
/// superview and an action, does not apply: each sits in a hosting view of
/// its own.
struct RadioButton<SelectionValue: Hashable>: NSViewRepresentable {
    typealias Coordinator = RadioButtonTarget

    private let title: String
    private let value: SelectionValue

    @Binding
    private var selection: SelectionValue

    init(_ title: String, value: SelectionValue, selection: Binding<SelectionValue>) {
        self.title = title
        self.value = value
        _selection = selection
    }

    func makeCoordinator() -> RadioButtonTarget {
        RadioButtonTarget()
    }

    func makeNSView(context: Context) -> NSButton {
        let button = NSButton(
            radioButtonWithTitle: title,
            target: context.coordinator,
            action: #selector(RadioButtonTarget.performAction(_:))
        )
        button.setContentHuggingPriority(.required, for: .horizontal)
        button.setContentCompressionResistancePriority(.required, for: .horizontal)
        return button
    }

    func updateNSView(_ button: NSButton, context: Context) {
        context.coordinator.action = { selection = value }
        button.title = title
        button.state = selection == value ? .on : .off
        button.isEnabled = context.environment.isEnabled
    }
}

/// The target of a `RadioButton`'s button, which runs what the latest update
/// of the view gave it. A class of its own rather than one nested in the
/// generic view, so its action method is a plain Objective-C selector.
@MainActor
final class RadioButtonTarget: NSObject {
    var action: () -> Void = {}

    @objc
    func performAction(_ sender: NSButton) {
        action()
    }
}
