import AppKit

/// Turns the colours LyricsX keeps in its preferences from their archived data
/// into `NSColor` and back for Cocoa bindings — what `NSKeyedUnarchiveFromData`
/// did, with secure coding: nothing but an `NSColor` comes out.
///
/// The data stays the same keyed archive GenericID's `.keyedArchive` writes
/// and reads, so a colour saved by an earlier version reads back unchanged,
/// and one written back here still reads in an earlier version.
///
/// Not an `NSSecureUnarchiveFromDataTransformer` subclass: that raises an
/// Objective-C exception for an archive holding a class it does not allow.
/// Here such a value reads as no colour; what the bound property then does
/// with nil is up to the property.
///
/// Nothing in the app binds colours any more, and the app no longer calls
/// `register()`: since proposal 0006 the settings window's pages and the
/// views that show the colours read them from the settings model. It stays
/// with its tests until it is deleted or finds a use. Code that binds a colour
/// through it again has to call `register()` first — bindings find the
/// transformer by `name` — which registers it once however often it is
/// called.
public final class SecureColorUnarchiveTransformer: ValueTransformer {
    public static let name = NSValueTransformerName("LyricsXSecureColorUnarchiveTransformer")

    override public class func transformedValueClass() -> AnyClass {
        NSColor.self
    }

    override public class func allowsReverseTransformation() -> Bool {
        true
    }

    override public func transformedValue(_ value: Any?) -> Any? {
        guard let data = value as? Data else {
            return nil
        }
        return try? NSKeyedUnarchiver.unarchivedObject(ofClass: NSColor.self, from: data)
    }

    override public func reverseTransformedValue(_ value: Any?) -> Any? {
        guard let colour = value as? NSColor else {
            return nil
        }
        return try? NSKeyedArchiver.archivedData(withRootObject: colour, requiringSecureCoding: true)
    }

    private static let registration: Void = {
        ValueTransformer.setValueTransformer(SecureColorUnarchiveTransformer(), forName: name)
    }()

    public static func register() {
        registration
    }
}
