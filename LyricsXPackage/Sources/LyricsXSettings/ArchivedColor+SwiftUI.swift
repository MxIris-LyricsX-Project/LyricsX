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

extension Binding where Value == ArchivedColor? {
    /// The binding a `ColorPicker` edits an optional stored colour through,
    /// where no colour means `fallbackColor`: the menu bar's karaoke
    /// progress, which follows the system accent colour until one is picked.
    ///
    /// While there is no colour the picker shows `fallbackColor`, and a write
    /// of that same colour leaves the colour unset. A picker writes back the
    /// colour it shows — when the colour panel is open and the shown colour
    /// changes under it, for one — and that must not turn the accent colour
    /// into a fixed copy of today's accent colour. Picking exactly the
    /// fallback colour therefore keeps following it, which looks the same.
    public func color(fallback fallbackColor: NSColor) -> Binding<Color> {
        Binding<Color> {
            Color(nsColor: wrappedValue?.color ?? fallbackColor)
        } set: { pickedSwiftUIColor in
            let pickedColor = NSColor(pickedSwiftUIColor)
            if wrappedValue == nil, ArchivedColor.looksTheSame(pickedColor, as: fallbackColor) {
                return
            }
            wrappedValue = ArchivedColor(pickedColor)
        }
    }
}

extension ArchivedColor {
    /// Whether the two colours draw alike in sRGB, to within what an 8-bit
    /// channel can tell apart; the colour panel hands back a colour of its
    /// own making, in its own colour space.
    static func looksTheSame(_ color: NSColor, as otherColor: NSColor) -> Bool {
        guard let standardColor = color.usingColorSpace(.sRGB),
              let otherStandardColor = otherColor.usingColorSpace(.sRGB) else {
            return color == otherColor
        }
        let tolerance = 0.5 / 255
        return abs(standardColor.redComponent - otherStandardColor.redComponent) <= tolerance
            && abs(standardColor.greenComponent - otherStandardColor.greenComponent) <= tolerance
            && abs(standardColor.blueComponent - otherStandardColor.blueComponent) <= tolerance
            && abs(standardColor.alphaComponent - otherStandardColor.alphaComponent) <= tolerance
    }
}
