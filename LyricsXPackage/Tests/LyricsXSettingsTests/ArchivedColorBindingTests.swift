import AppKit
import LyricsXSettings
import SwiftUI
import Testing

// The colour pickers on the Desktop Lyrics and Lyrics Window pages edit the
// model's archived colours through `Binding<ArchivedColor>.color`. A picker
// reads the colour and writes back what the user picks, so a colour the user
// did not change has to come back as it went in — colour space, catalog name
// and alpha included — or merely opening the colour panel would change it.

/// Holds the stored colour the binding under test reads and writes, the way
/// the settings model holds it for a page.
private final class ArchivedColorStorage: @unchecked Sendable {
    var archivedColor: ArchivedColor

    init(_ archivedColor: ArchivedColor) {
        self.archivedColor = archivedColor
    }

    var binding: Binding<ArchivedColor> {
        Binding(get: { self.archivedColor }, set: { self.archivedColor = $0 })
    }
}

/// The kinds of colour the model holds: what earlier versions stored came
/// from colour wells in every one of these spaces.
enum StoredColorSample: String, CaseIterable, Sendable {
    case standardRGB
    case calibratedRGB
    case displayP3
    case calibratedGray
    case catalog
    case translucentStandardRGB
    case transparentCalibratedGray

    var color: NSColor {
        switch self {
        case .standardRGB:
            NSColor(srgbRed: 0.2, green: 0.4, blue: 0.6, alpha: 1)
        case .calibratedRGB:
            NSColor(calibratedRed: 0.058, green: 0.0555, blue: 1, alpha: 1)
        case .displayP3:
            NSColor(displayP3Red: 1, green: 0.1, blue: 0.3, alpha: 0.8)
        case .calibratedGray:
            NSColor(calibratedWhite: 0.3, alpha: 0.6)
        case .catalog:
            NSColor.systemBlue
        case .translucentStandardRGB:
            NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.35)
        case .transparentCalibratedGray:
            NSColor(calibratedWhite: 0, alpha: 0)
        }
    }
}

@Test(arguments: StoredColorSample.allCases)
func colourPickersRoundTripArchivedColours(sample: StoredColorSample) throws {
    let storedColor = sample.color
    let storage = ArchivedColorStorage(ArchivedColor(storedColor))
    let colorBinding = storage.binding.color

    // What a picker does with a colour the user leaves alone.
    colorBinding.wrappedValue = colorBinding.wrappedValue

    let roundTrippedColor = try #require(storage.archivedColor.color)
    #expect(roundTrippedColor == storedColor)
    #expect(roundTrippedColor.type == storedColor.type)
    #expect(roundTrippedColor.alphaComponent == storedColor.alphaComponent)
    if storedColor.type == .componentBased {
        #expect(roundTrippedColor.colorSpace == storedColor.colorSpace)
    }
}

@Test
func pickingAColourWithOpacityStoresItsAlpha() throws {
    let storage = ArchivedColorStorage(ArchivedColor(NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)))
    let pickedColor = NSColor(srgbRed: 0.1, green: 0.2, blue: 0.3, alpha: 0.25)

    storage.binding.color.wrappedValue = Color(nsColor: pickedColor)

    let storedColor = try #require(storage.archivedColor.color)
    #expect(storedColor == pickedColor)
    #expect(storedColor.alphaComponent == 0.25)
}

@Test
func anArchiveThatIsNotAColourShowsAsClear() {
    let storage = ArchivedColorStorage(ArchivedColor(archivedData: Data("not a colour".utf8)))

    let shownColor = NSColor(storage.binding.color.wrappedValue)

    #expect(shownColor.alphaComponent == 0)
}
