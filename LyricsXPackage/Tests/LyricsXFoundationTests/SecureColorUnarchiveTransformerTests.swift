import AppKit
import Testing
@testable import LyricsXFoundation

struct SecureColorUnarchiveTransformerTests {
    /// How GenericID's `.keyedArchive` and the `NSKeyedUnarchiveFromData`
    /// binding stored a colour: a keyed archive made without secure coding.
    private func insecureArchive(_ object: Any) throws -> Data {
        try NSKeyedArchiver.archivedData(withRootObject: object, requiringSecureCoding: false)
    }

    /// How an earlier version reads the colour back.
    private func insecureUnarchive(_ data: Data) throws -> Any? {
        let unarchiver = try NSKeyedUnarchiver(forReadingFrom: data)
        unarchiver.requiresSecureCoding = false
        defer { unarchiver.finishDecoding() }
        return unarchiver.decodeObject(forKey: NSKeyedArchiveRootObjectKey)
    }

    private func readThroughTransformer(_ data: Data) -> NSColor? {
        SecureColorUnarchiveTransformer().transformedValue(data) as? NSColor
    }

    @Test func anSRGBColourArchivedWithoutSecureCodingReadsBackUnchanged() throws {
        let colour = NSColor(srgbRed: 0.1985, green: 1, blue: 0.8664, alpha: 1)

        let readColour = readThroughTransformer(try insecureArchive(colour))

        #expect(readColour == colour)
    }

    /// What the colour panel can hand a colour well besides sRGB: its other
    /// colour spaces, its CMYK sliders, a display's profile picked from its
    /// colour space menu, and the system's catalogue colours.
    static let coloursFromOtherColourSpaces: [NSColor] = [
        NSColor(displayP3Red: 0.9, green: 0.2, blue: 0.4, alpha: 1),
        NSColor(calibratedRed: 0.0581, green: 0.0555, blue: 1, alpha: 0.6),
        NSColor(genericGamma22White: 0.3, alpha: 0.5),
        NSColor(deviceRed: 0.2, green: 0.4, blue: 0.6, alpha: 1),
        NSColor(deviceCyan: 0.1, magenta: 0.7, yellow: 0.2, black: 0.05, alpha: 1),
        colourInADisplayProfile(),
        NSColor.controlAccentColor,
    ]

    /// A colour in a colour space carrying its own ICC profile, as one
    /// picked through a display's profile is.
    private static func colourInADisplayProfile() -> NSColor {
        let colourSpace = NSColorSpace(cgColorSpace: CGColorSpace(name: CGColorSpace.adobeRGB1998)!)!
        let colourSpaceWithProfile = colourSpace.iccProfileData.flatMap(NSColorSpace.init(iccProfileData:)) ?? colourSpace
        let components: [CGFloat] = [0.25, 0.5, 0.75, 1]
        return NSColor(colorSpace: colourSpaceWithProfile, components: components, count: components.count)
    }

    @Test(arguments: coloursFromOtherColourSpaces)
    func coloursFromOtherColourSpacesAndWithTransparencyReadBackUnchanged(colour: NSColor) throws {
        let readColour = readThroughTransformer(try insecureArchive(colour))

        #expect(readColour == colour)
    }

    /// The fallbacks `AppDelegate.registerUserDefaults()` registers, which
    /// GenericID archives the same way.
    static let registeredDefaultColours: [NSColor] = [
        #colorLiteral(red: 1, green: 1, blue: 1, alpha: 1),
        #colorLiteral(red: 0.1985405816, green: 1, blue: 0.8664234302, alpha: 1),
        #colorLiteral(red: 0, green: 1, blue: 0.8333333333, alpha: 1),
        #colorLiteral(red: 0, green: 0, blue: 0, alpha: 0.6041579279),
        #colorLiteral(red: 0.7540688515, green: 0.7540867925, blue: 0.7540771365, alpha: 1),
        #colorLiteral(red: 0.8866666667, green: 1, blue: 0.8, alpha: 1),
    ]

    @Test(arguments: registeredDefaultColours)
    func theDefaultColoursTheAppRegistersReadBackUnchanged(colour: NSColor) throws {
        let readColour = readThroughTransformer(try insecureArchive(colour))

        #expect(readColour == colour)
    }

    @Test(arguments: [NSColor(srgbRed: 0.3, green: 0.6, blue: 0.9, alpha: 0.8)] + coloursFromOtherColourSpaces)
    func dataWrittenBackStillReadsWithoutSecureCoding(colour: NSColor) throws {
        let writtenData = try #require(SecureColorUnarchiveTransformer().reverseTransformedValue(colour) as? Data)

        #expect(try insecureUnarchive(writtenData) as? NSColor == colour)
        #expect(SecureColorUnarchiveTransformer().transformedValue(writtenData) as? NSColor == colour)
    }

    @Test func dataHoldingSomethingOtherThanAColourReadsAsNothing() throws {
        let transformer = SecureColorUnarchiveTransformer()

        // An archive of another class, which NSSecureUnarchiveFromDataTransformer
        // would raise for.
        #expect(transformer.transformedValue(try insecureArchive("Not a colour")) == nil)
        // A value that is not data at all, as `defaults write -string` leaves.
        #expect(transformer.transformedValue("Not a colour") == nil)
        // Data that is no archive.
        #expect(transformer.transformedValue(Data([0x00, 0x01, 0x02, 0xFF])) == nil)
    }

    @Test func nothingReadsAndWritesBackAsNothing() {
        let transformer = SecureColorUnarchiveTransformer()

        #expect(transformer.transformedValue(nil) == nil)
        #expect(transformer.reverseTransformedValue(nil) == nil)
    }

    @Test func registeringMakesTheTransformerAvailableByName() {
        SecureColorUnarchiveTransformer.register()

        #expect(ValueTransformer(forName: SecureColorUnarchiveTransformer.name) is SecureColorUnarchiveTransformer)
    }
}
