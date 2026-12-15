import AppKit
import SwiftUI

extension ArchivedColor {
    /// The archived colour as SwiftUI shows it, and the archive of the colour
    /// a SwiftUI control picks.
    ///
    /// `Color(nsColor:)` wraps the colour and `NSColor(_:)` hands the same
    /// colour back, so a colour read and written unchanged keeps its colour
    /// space, catalog name and alpha. An archive that holds no colour shows as
    /// clear.
    public var swiftUIColor: Color {
        get {
            Color(nsColor: color ?? .clear)
        }
        set {
            self = ArchivedColor(NSColor(newValue))
        }
    }
}

extension Binding where Value == ArchivedColor {
    /// The binding a `ColorPicker` edits a stored colour through.
    public var color: Binding<Color> {
        self[dynamicMember: \.swiftUIColor]
    }
}
