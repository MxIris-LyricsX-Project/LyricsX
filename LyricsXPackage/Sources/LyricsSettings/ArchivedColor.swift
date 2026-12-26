import AppKit
import Combine

/// A colour kept as the keyed archive `UserDefaults` held for it.
///
/// The app stored colours through GenericID's keyed-archive transformer.
/// Keeping the archive itself — base64 in `Settings.json` — rather than the
/// colour's components keeps its colour space and catalog name, and lets the
/// migration copy the bytes unchanged.
public struct ArchivedColor: Codable, Sendable, Equatable {
    /// An `NSKeyedArchiver` archive whose root object is an `NSColor`.
    public let archivedData: Data

    /// Archives `color` as GenericID's keyed-archive transformer did.
    public init(_ color: NSColor) {
        // NSColor supports secure coding, so asking for it changes nothing in
        // the archive; it only makes a non-colour fail here rather than later.
        archivedData = (try? NSKeyedArchiver.archivedData(withRootObject: color, requiringSecureCoding: true)) ?? Data()
    }

    /// Wraps an archive exactly as it was stored.
    public init(archivedData: Data) {
        self.archivedData = archivedData
    }

    /// The archived colour, or `nil` when the data is not a colour.
    public var color: NSColor? {
        try? NSKeyedUnarchiver.unarchivedObject(ofClass: NSColor.self, from: archivedData)
    }

    public init(from decoder: any Decoder) throws {
        archivedData = try decoder.singleValueContainer().decode(Data.self)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(archivedData)
    }
}

extension SettingsSnapshotReader {
    /// The colour at `keyPath` now, then each time it changes, sent on the
    /// thread that wrote it (the main thread): what a view that draws in the
    /// colour subscribes to. An archive that holds no colour sends nothing,
    /// so the view keeps the colour it has.
    public func colorPublisher(for keyPath: KeyPath<SettingsSnapshot, ArchivedColor>) -> AnyPublisher<NSColor, Never> {
        publisher(for: keyPath)
            .compactMap(\.color)
            .eraseToAnyPublisher()
    }
}
