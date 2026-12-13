import AppKit
import LyricsXFoundation

/// What `ToolbarSearchFieldProbe` saw of one search field after the toolbar
/// laid it out.
package struct ToolbarSearchFieldState: Codable, Sendable {
    package var placeholder: String
    /// Whether the search button still shows the image the panel gave it.
    package var keepsGivenSearchButtonImage: Bool
    /// The image the search button shows, as `NSImage.description` puts it.
    package var searchButtonImageDescription: String?
    package var controlSize: UInt
    package var isBezeled: Bool
    package var bezelStyle: UInt
    package var drawsBackground: Bool
    /// Whether the item holding the field is an `NSSearchToolbarItem`,
    /// which the toolbar puts on its glass.
    package var itemIsSearchItem: Bool
    /// The width of the outline the field draws itself; zero for none.
    package var outlineWidth: Double
    /// Whether the field is in a window's view hierarchy at all.
    package var isInWindow: Bool
}

/// What `ToolbarSearchFieldProbe` saw in the window's toolbar.
package struct ToolbarSearchFieldReport: Codable, Sendable {
    /// The border the fields were given, `LyricsSearchPanelSearchFieldBorder`.
    package var border: String
    package var fields: [ToolbarSearchFieldState]
    /// What kept the probe from looking, if anything did.
    package var problem: String?
}

/// Puts the Search Lyrics panel's two search fields in the toolbar of a real
/// window set up like the panel's, the way the stacked layout does, gives
/// them a border, and reports what the toolbar left of them once
/// `settleSeconds` passed.
@MainActor
package enum ToolbarSearchFieldProbe {
    /// Shows the window, reports, and closes it. Returns through `completion`
    /// on the main queue.
    package static func run(
        border: LyricsSearchPanelSearchFieldBorder,
        settleSeconds: Double,
        completion: @escaping @MainActor (ToolbarSearchFieldReport) -> Void
    ) {
        let session = ToolbarSearchFieldSession(border: border)
        session.show()
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(max(settleSeconds, 0.5) * 1_000_000_000))
            completion(session.report())
            session.close()
        }
    }
}

@MainActor
private final class ToolbarSearchFieldSession: NSObject, NSToolbarDelegate {
    private let titleField = LyricsSearchPanelSearchField(symbolName: "music.note", placeholder: "Title")
    private let artistField = LyricsSearchPanelSearchField(symbolName: "person", placeholder: "Artist")
    private let border: LyricsSearchPanelSearchFieldBorder
    private let givenImages: [ObjectIdentifier: NSImage?]
    private var items: [NSToolbarItem.Identifier: NSToolbarItem] = [:]
    private let window = NSWindow(
        contentRect: NSRect(x: 200, y: 200, width: 720, height: 360),
        styleMask: [.titled, .closable, .miniaturizable, .resizable],
        backing: .buffered,
        defer: false
    )

    private static let titleIdentifier = NSToolbarItem.Identifier("SearchLyricsPanel.TitleField")
    private static let artistIdentifier = NSToolbarItem.Identifier("SearchLyricsPanel.ArtistField")

    init(border: LyricsSearchPanelSearchFieldBorder) {
        self.border = border
        var givenImages: [ObjectIdentifier: NSImage?] = [:]
        for searchField in [titleField, artistField] {
            givenImages[ObjectIdentifier(searchField)] = (searchField.cell as? NSSearchFieldCell)?.searchButtonCell?.image
        }
        self.givenImages = givenImages
        super.init()
        for (identifier, searchField) in [(Self.titleIdentifier, titleField), (Self.artistIdentifier, artistField)] {
            searchField.widthAnchor.constraint(greaterThanOrEqualToConstant: 140).isActive = true
            searchField.widthAnchor.constraint(lessThanOrEqualToConstant: 420).isActive = true
            let item: NSToolbarItem
            if border.holdsFieldsInSearchItems {
                let searchItem = NSSearchToolbarItem(itemIdentifier: identifier)
                searchItem.searchField = searchField
                item = searchItem
            } else {
                item = NSToolbarItem(itemIdentifier: identifier)
                item.view = searchField
            }
            item.label = searchField.placeholderString ?? ""
            searchField.showsOutline = border.fieldsDrawOutline
            items[identifier] = item
        }
    }

    func show() {
        window.isReleasedWhenClosed = false
        window.titleVisibility = .hidden
        window.toolbarStyle = .unified
        let toolbar = NSToolbar(identifier: "ToolbarSearchFieldProbe")
        toolbar.delegate = self
        toolbar.allowsUserCustomization = false
        toolbar.displayMode = .iconOnly
        window.toolbar = toolbar
        window.orderFrontRegardless()
    }

    func report() -> ToolbarSearchFieldReport {
        let fields = [titleField, artistField].map { searchField in
            let searchButtonImage = (searchField.cell as? NSSearchFieldCell)?.searchButtonCell?.image
            let givenImage = givenImages[ObjectIdentifier(searchField)] ?? nil
            let item = items.values.first { $0.view === searchField || ($0 as? NSSearchToolbarItem)?.searchField === searchField }
            return ToolbarSearchFieldState(
                placeholder: searchField.placeholderString ?? "",
                keepsGivenSearchButtonImage: givenImage != nil && searchButtonImage === givenImage,
                searchButtonImageDescription: searchButtonImage.map { String(describing: $0) },
                controlSize: searchField.controlSize.rawValue,
                isBezeled: searchField.isBezeled,
                bezelStyle: searchField.bezelStyle.rawValue,
                drawsBackground: searchField.drawsBackground,
                itemIsSearchItem: item is NSSearchToolbarItem,
                outlineWidth: Double(searchField.layer?.borderWidth ?? 0),
                isInWindow: searchField.window != nil
            )
        }
        let problem = fields.allSatisfy(\.isInWindow) ? nil : "a search field never reached the window"
        return ToolbarSearchFieldReport(border: border.rawValue, fields: fields, problem: problem)
    }

    func close() {
        window.close()
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        items[itemIdentifier]
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        LyricsSearchPanelSearchFieldBorder.separatesFields
            ? [Self.titleIdentifier, .space, Self.artistIdentifier]
            : [Self.titleIdentifier, Self.artistIdentifier]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [Self.titleIdentifier, .space, Self.artistIdentifier]
    }
}
