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
    typealias Coordinator = ButtonActionTarget

    private let title: String
    private let value: SelectionValue

    @Binding
    private var selection: SelectionValue

    init(_ title: String, value: SelectionValue, selection: Binding<SelectionValue>) {
        self.title = title
        self.value = value
        _selection = selection
    }

    func makeCoordinator() -> ButtonActionTarget {
        ButtonActionTarget()
    }

    func makeNSView(context: Context) -> NSButton {
        let button = NSButton(
            radioButtonWithTitle: title,
            target: context.coordinator,
            action: #selector(ButtonActionTarget.performAction(_:))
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
