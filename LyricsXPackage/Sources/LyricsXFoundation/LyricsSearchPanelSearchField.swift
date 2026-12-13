import AppKit

/// The Search Lyrics panel's title and artist fields, which both layouts
/// show: in the sidebar of the split layout, in the toolbar of the stacked
/// one.
///
/// Each shows its own symbol where the magnifying glass usually goes, and
/// keeps it. A search field puts the glass back whenever its control size
/// changes, and from macOS 26 a toolbar makes every field it holds large, so
/// a symbol set once is gone by the time the toolbar shows the field.
public final class LyricsSearchPanelSearchField: NSSearchField {
    override public class var cellClass: AnyClass? {
        get { LyricsSearchPanelSearchFieldCell.self }
        set {}
    }

    public convenience init(symbolName: String, placeholder: String) {
        self.init(frame: .zero)
        placeholderString = placeholder
        setAccessibilityLabel(placeholder)
        sendsWholeSearchString = true
        searchFieldCell?.searchButtonSymbol = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)
        translatesAutoresizingMaskIntoConstraints = false
    }

    /// Draws a rounded outline and a faint fill around the field, which a
    /// toolbar from macOS 26 draws none of for a field off its glass.
    public var showsOutline = false {
        didSet { updateOutline() }
    }

    private var searchFieldCell: LyricsSearchPanelSearchFieldCell? {
        cell as? LyricsSearchPanelSearchFieldCell
    }

    override public func layout() {
        super.layout()
        if showsOutline {
            layer?.cornerRadius = bounds.height / 2
        }
    }

    override public func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateOutline()
    }

    private func updateOutline() {
        guard showsOutline else {
            layer?.borderWidth = 0
            layer?.backgroundColor = nil
            return
        }
        wantsLayer = true
        guard let layer else { return }
        layer.cornerRadius = bounds.height / 2
        layer.borderWidth = 1
        // Layer colors are fixed values: resolve them for this appearance,
        // and again whenever it changes.
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer.borderColor = NSColor.separatorColor.cgColor
            layer.backgroundColor = NSColor.quaternarySystemFill.cgColor
        }
    }
}

/// How the stacked layout of the Search Lyrics panel outlines its two search
/// fields in the toolbar. From macOS 26 a toolbar draws nothing around a
/// field in a plain view item, so without one the fields read as loose text.
/// Earlier systems draw the field's own bezel, and ignore this.
///
/// Picked in the Lab pane, or with `defaults write` under `userDefaultsKey`;
/// an open panel follows at once, so the two can be compared.
public enum LyricsSearchPanelSearchFieldBorder: String, CaseIterable, Sendable {
    /// Each field in a search item, which the toolbar puts on its glass like
    /// the search button.
    case glass
    /// A rounded outline each field draws itself, with a space between the
    /// two.
    case outline

    public static let userDefaultsKey = "LyricsSearchPanelSearchFieldBorder"
    public static let `default`: LyricsSearchPanelSearchFieldBorder = .glass

    public static func resolve(from userDefaults: UserDefaults) -> LyricsSearchPanelSearchFieldBorder {
        guard let rawValue = userDefaults.string(forKey: userDefaultsKey),
              let border = LyricsSearchPanelSearchFieldBorder(rawValue: rawValue) else {
            return .default
        }
        return border
    }

    /// Makes this the border `resolve(from:)` reads back.
    public func store(in userDefaults: UserDefaults) {
        userDefaults.set(rawValue, forKey: Self.userDefaultsKey)
    }

    /// Whether the toolbar holds each field in an `NSSearchToolbarItem`
    /// rather than a plain view item. Setting `isBordered` on a view item
    /// does not put it on the glass: it hands the flag to the field, which
    /// then draws a square bezel.
    public var holdsFieldsInSearchItems: Bool {
        guard #available(macOS 26, *) else { return false }
        return self == .glass
    }

    /// Whether each field draws its own outline, `LyricsSearchPanelSearchField.showsOutline`.
    public var fieldsDrawOutline: Bool {
        guard #available(macOS 26, *) else { return false }
        return self == .outline
    }

    /// Whether a space item goes between the two fields. From macOS 26 the
    /// toolbar sets them edge to edge, whichever border they have.
    public static var separatesFields: Bool {
        if #available(macOS 26, *) { true } else { false }
    }
}

final class LyricsSearchPanelSearchFieldCell: NSSearchFieldCell {
    /// What the search button shows instead of the magnifying glass.
    var searchButtonSymbol: NSImage? {
        didSet { applySearchButtonSymbol() }
    }

    // Setting the control size puts the magnifying glass back without going
    // through resetSearchButtonCell(), so both have to apply the symbol again.
    override var controlSize: NSControl.ControlSize {
        didSet { applySearchButtonSymbol() }
    }

    override func resetSearchButtonCell() {
        super.resetSearchButtonCell()
        applySearchButtonSymbol()
    }

    private func applySearchButtonSymbol() {
        guard let searchButtonSymbol else { return }
        searchButtonCell?.image = searchButtonSymbol
    }
}
