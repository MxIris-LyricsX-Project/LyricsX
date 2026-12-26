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

    /// Whether a toolbar holds the field in an `NSSearchToolbarItem`, which
    /// it puts on its glass like the search button, rather than in a plain
    /// view item. From macOS 26 a toolbar draws nothing around a field in a
    /// plain view item, so it reads as loose text; and setting `isBordered`
    /// on a view item does not put it on the glass, but hands the flag to
    /// the field, which then draws a square bezel. Earlier systems draw the
    /// field's own bezel in a plain view item.
    public static var toolbarHoldsFieldsInSearchItems: Bool {
        if #available(macOS 26, *) { true } else { false }
    }

    /// Whether a space item goes between the panel's two fields in a
    /// toolbar, which from macOS 26 sets them edge to edge.
    public static var toolbarSeparatesFields: Bool {
        if #available(macOS 26, *) { true } else { false }
    }

    private var searchFieldCell: LyricsSearchPanelSearchFieldCell? {
        cell as? LyricsSearchPanelSearchFieldCell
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
