import AppKit
import LyricsXFoundation

/// The controls the Search Lyrics panel shows, one set whichever layout
/// arranges them. `SearchLyricsViewController` wires them to its logic; the
/// layout only decides where each one goes and how the results table looks.
@MainActor
final class SearchLyricsPanelControls {
    let titleField = SearchLyricsPanelControls.makeSearchField(
        symbolName: "music.note",
        placeholder: NSLocalizedString("Title", comment: "Search Lyrics panel: the song title search field's placeholder, and the results table's Title column")
    )
    let artistField = SearchLyricsPanelControls.makeSearchField(
        symbolName: "person",
        placeholder: NSLocalizedString("Artist", comment: "Search Lyrics panel: the artist search field's placeholder, and the results table's Artist column")
    )
    let searchButton = SearchLyricsPanelControls.makeSearchButton()
    let progressIndicator = SearchLyricsPanelControls.makeProgressIndicator()

    let resultsTableView = NSTableView()
    let resultsScrollView = NSScrollView()

    let artworkView = SearchResultArtworkView()
    let tagsView = SearchResultTagsView()
    let lyricsPreviewView = ScrollLyricsView(frame: NSRect(x: 0, y: 0, width: 480, height: 320))
    let previewPlaceholderLabel = SearchLyricsPanelControls.makePreviewPlaceholderLabel()

    let applyButton = SearchLyricsPanelControls.makeApplyButton()

    /// How many results the search found; empty while there are none.
    let resultCountLabel = SearchLyricsPanelControls.makeCaptionLabel()
    /// The stacked layout's reminder that a result can be dragged out.
    let dragHintLabel = SearchLyricsPanelControls.makeCaptionLabel(NSLocalizedString(
        "Drag a result to Finder to save it as a file.",
        comment: "Search Lyrics panel: hint beside the result count that a result row can be dragged out as a lyrics file"
    ))
    /// The split layout's caption under the preview.
    let previewCaptionLabel = SearchLyricsPanelControls.makeCaptionLabel(NSLocalizedString(
        "Follows playback · Double-click a line to jump there",
        comment: "Search Lyrics panel: caption under the preview of the selected result"
    ))
    /// The selected result's title and artist, beside its cover in the split layout.
    let selectedTitleLabel = SearchLyricsPanelControls.makeSelectedResultLabel(font: .systemFont(ofSize: 20, weight: .bold), color: .labelColor)
    let selectedArtistLabel = SearchLyricsPanelControls.makeSelectedResultLabel(font: .systemFont(ofSize: 14), color: .secondaryLabelColor)

    init() {
        resultsScrollView.documentView = resultsTableView
        resultsScrollView.hasVerticalScroller = true
        resultsScrollView.autohidesScrollers = true
        resultsScrollView.drawsBackground = false
        resultsTableView.backgroundColor = .clear
        resultsTableView.allowsEmptySelection = true
        resultsTableView.allowsMultipleSelection = false
        resultsTableView.gridStyleMask = []
    }

    private static func makeSearchField(symbolName: String, placeholder: String) -> NSSearchField {
        let searchField = NSSearchField()
        searchField.placeholderString = placeholder
        searchField.setAccessibilityLabel(placeholder)
        searchField.sendsWholeSearchString = true
        if let searchButtonCell = (searchField.cell as? NSSearchFieldCell)?.searchButtonCell {
            searchButtonCell.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)
        }
        searchField.translatesAutoresizingMaskIntoConstraints = false
        return searchField
    }

    private static func makeSearchButton() -> NSButton {
        let title = NSLocalizedString("Search", comment: "Lyrics window context menu")
        let image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: title)
        let button = NSButton(image: image ?? NSImage(), target: nil, action: nil)
        button.bezelStyle = .toolbar
        button.toolTip = title
        button.isEnabled = false
        return button
    }

    private static func makeProgressIndicator() -> NSProgressIndicator {
        let progressIndicator = NSProgressIndicator()
        progressIndicator.style = .spinning
        progressIndicator.controlSize = .small
        progressIndicator.isDisplayedWhenStopped = false
        progressIndicator.translatesAutoresizingMaskIntoConstraints = false
        // A spinning indicator reports no intrinsic size, and a toolbar item
        // measures its view on the spot.
        NSLayoutConstraint.activate([
            progressIndicator.widthAnchor.constraint(equalToConstant: 16),
            progressIndicator.heightAnchor.constraint(equalToConstant: 16),
        ])
        return progressIndicator
    }

    private static func makePreviewPlaceholderLabel() -> NSTextField {
        let label = NSTextField(labelWithString: NSLocalizedString(
            "Select a result to preview it with the song.",
            comment: "Search Lyrics panel: shown where the selected result's lyrics play along, while no result is selected"
        ))
        label.textColor = .tertiaryLabelColor
        label.alignment = .center
        label.lineBreakMode = .byWordWrapping
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }

    private static func makeCaptionLabel(_ text: String = "") -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        label.textColor = .tertiaryLabelColor
        label.lineBreakMode = .byTruncatingTail
        label.translatesAutoresizingMaskIntoConstraints = false
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return label
    }

    private static func makeSelectedResultLabel(font: NSFont, color: NSColor) -> NSTextField {
        let label = NSTextField(labelWithString: "")
        label.font = font
        label.textColor = color
        label.lineBreakMode = .byTruncatingTail
        label.translatesAutoresizingMaskIntoConstraints = false
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return label
    }

    private static func makeApplyButton() -> NSButton {
        let button = NSButton(title: NSLocalizedString("Apply", comment: "Search Lyrics panel: puts the selected result's lyrics on screen for the playing track"), target: nil, action: nil)
        button.bezelStyle = .push
        button.controlSize = .large
        if #available(macOS 26.0, *) {
            button.tintProminence = .primary
        } else {
            button.bezelColor = .controlAccentColor
        }
        return button
    }
}

/// The selected result's cover: rounded, with a soft shadow, the placeholder
/// artwork while there is none.
final class SearchResultArtworkView: NSView {
    private let imageView = NSImageView()

    var image: NSImage? {
        get { imageView.image }
        set { imageView.image = newValue }
    }

    var cornerRadius: CGFloat = 12 {
        didSet { imageView.layer?.cornerRadius = cornerRadius }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        let shadow = NSShadow()
        shadow.shadowBlurRadius = 14
        shadow.shadowOffset = NSSize(width: 0, height: -4)
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
        self.shadow = shadow

        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.wantsLayer = true
        imageView.layer?.cornerRadius = cornerRadius
        imageView.layer?.masksToBounds = true
        imageView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(imageView)
        NSLayoutConstraint.activate([
            imageView.leadingAnchor.constraint(equalTo: leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo: trailingAnchor),
            imageView.topAnchor.constraint(equalTo: topAnchor),
            imageView.bottomAnchor.constraint(equalTo: bottomAnchor),
            heightAnchor.constraint(equalTo: widthAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

/// A rounded panel filled with a faint label colour, behind the stacked
/// layout's preview.
final class SearchLyricsPreviewCardView: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = 14
        translatesAutoresizingMaskIntoConstraints = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.035).cgColor
        layer?.borderColor = NSColor.labelColor.withAlphaComponent(0.06).cgColor
        layer?.borderWidth = 1
    }
}
