/// How the settings window lays out its pages.
///
/// The raw values are what `Settings.json` stores.
public enum SettingsWindowStyle: String, CaseIterable, Codable, Sendable {
    /// A sidebar of ten pages beside the selected one. The default.
    case sidebar

    /// The old window's six panes as tabs in the toolbar.
    case toolbar

    /// Reads a style this build does not know — one a later build wrote, or
    /// anything that is not a style — as ``sidebar``, so that a file written
    /// by a newer version still opens the window after a downgrade.
    ///
    /// The field's `@Default` in `Settings.General` falls back the same way
    /// for a value that fails to decode; this keeps the type from throwing
    /// wherever else it is decoded.
    public init(from decoder: any Decoder) throws {
        let storedValue = try? decoder.singleValueContainer().decode(String.self)
        self = storedValue.flatMap(Self.init(rawValue:)) ?? .sidebar
    }
}
