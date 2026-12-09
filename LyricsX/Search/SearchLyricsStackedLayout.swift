import AppKit
import LyricsXFoundation
import SnapKit
import UIFoundation

/// The panel's original arrangement, restyled: the search fields and the
/// search button in the toolbar, the results table above with the cover beside
/// it, the preview in a rounded card below, and a bottom bar with the result
/// count and Apply.
@MainActor
enum SearchLyricsStackedLayout {
    static let defaultContentSize = NSSize(width: 720, height: 760)
    static let minimumContentSize = NSSize(width: 600, height: 600)

    /// Lays `controls` out in `view`.
    static func install(_ controls: SearchLyricsPanelControls, in view: NSView) {
        configureResultsTable(controls.resultsTableView)

        let artworkColumn = NSView()
        let previewCard = SearchLyricsPreviewCardView()
        let statusStackView = NSStackView(views: [controls.resultCountLabel, controls.dragHintLabel])
        statusStackView.orientation = .horizontal
        statusStackView.spacing = 12
        // The count hides while there is none, and the hint moves up to the edge.
        statusStackView.detachesHiddenViews = true

        view.addSubview(controls.resultsScrollView)
        view.addSubview(artworkColumn)
        artworkColumn.addSubview(controls.artworkView)
        artworkColumn.addSubview(controls.tagsView)
        view.addSubview(previewCard)
        previewCard.addSubview(controls.lyricsPreviewView)
        previewCard.addSubview(controls.previewPlaceholderLabel)
        view.addSubview(statusStackView)
        view.addSubview(controls.applyButton)

        controls.resultsScrollView.snp.makeConstraints { make in
            make.top.equalToSuperview().offset(6)
            make.leading.equalToSuperview().offset(14)
            make.height.equalTo(290)
        }
        artworkColumn.snp.makeConstraints { make in
            make.top.equalTo(controls.resultsScrollView).offset(4)
            make.leading.equalTo(controls.resultsScrollView.snp.trailing).offset(14)
            make.trailing.equalToSuperview().inset(16)
            make.width.equalTo(200)
        }
        controls.artworkView.snp.makeConstraints { make in
            make.top.leading.trailing.equalToSuperview()
        }
        controls.tagsView.snp.makeConstraints { make in
            make.top.equalTo(controls.artworkView.snp.bottom).offset(12)
            make.centerX.equalToSuperview()
            make.leading.greaterThanOrEqualToSuperview()
            make.bottom.equalToSuperview()
        }
        previewCard.snp.makeConstraints { make in
            make.top.equalTo(controls.resultsScrollView.snp.bottom).offset(12)
            make.top.greaterThanOrEqualTo(artworkColumn.snp.bottom).offset(12)
            make.leading.equalToSuperview().offset(14)
            make.trailing.equalToSuperview().inset(14)
        }
        controls.lyricsPreviewView.snp.makeConstraints { make in
            make.edges.equalToSuperview().inset(NSEdgeInsets(top: 4, left: 8, bottom: 4, right: 8))
            // The storyboard's floor: the preview's edge fades and centring
            // divide by its height.
            make.height.greaterThanOrEqualTo(200)
        }
        controls.previewPlaceholderLabel.snp.makeConstraints { make in
            make.center.equalToSuperview()
            make.leading.greaterThanOrEqualToSuperview().offset(20)
        }
        controls.applyButton.snp.makeConstraints { make in
            make.top.equalTo(previewCard.snp.bottom).offset(14)
            make.trailing.equalToSuperview().inset(16)
            make.bottom.equalToSuperview().inset(14)
        }
        statusStackView.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(18)
            make.centerY.equalTo(controls.applyButton)
            make.trailing.lessThanOrEqualTo(controls.applyButton.snp.leading).offset(-12)
        }
    }

    static func makeToolbar(for controls: SearchLyricsPanelControls) -> NSToolbar {
        for searchField in [controls.titleField, controls.artistField] {
            // Measured by the toolbar from these: a floor and room to grow.
            // Nothing between them above priority 200, or the toolbar's own
            // measuring pulls lose and both ends come out the same width.
            searchField.snp.makeConstraints { make in
                make.width.greaterThanOrEqualTo(140)
                make.width.lessThanOrEqualTo(420)
            }
        }
        // Labels name the items in the overflow menu and to VoiceOver.
        let toolbar = NSToolbar("SearchLyricsPanel.Stacked", allowsUserCustomization: false) {
            NSToolbar.View(NSToolbarItem.Identifier("SearchLyricsPanel.TitleField"), view: controls.titleField)
                .label(controls.titleField.placeholderString)
            NSToolbar.View(NSToolbarItem.Identifier("SearchLyricsPanel.ArtistField"), view: controls.artistField)
                .label(controls.artistField.placeholderString)
            // On macOS 26 the spinner otherwise shares the search button's
            // glass, and while stopped leaves an empty slot in it. Setting
            // isBordered, though it already reads false, is what keeps the
            // item off the glass, like the search fields.
            NSToolbar.View(NSToolbarItem.Identifier("SearchLyricsPanel.Progress"), view: controls.progressIndicator)
                .isBordered(false)
            NSToolbar.Button(NSToolbarItem.Identifier("SearchLyricsPanel.Search"), button: controls.searchButton)
                .label(controls.searchButton.toolTip)
        }
        toolbar.displayMode = .iconOnly
        return toolbar
    }

    private static func configureResultsTable(_ tableView: NSTableView) {
        LyricsSearchResultsTable.configure(
            tableView,
            identifier: { column in
                switch column {
                case .title: .searchResultColumnTitle
                case .artist: .searchResultColumnArtist
                case .source: .searchResultColumnSource
                case .score: .searchResultColumnQuality
                }
            },
            title: { column in
                switch column {
                case .title: NSLocalizedString("Title", comment: "Search Lyrics panel: the song title search field's placeholder, and the results table's Title column")
                case .artist: NSLocalizedString("Artist", comment: "Search Lyrics panel: the artist search field's placeholder, and the results table's Artist column")
                case .source: NSLocalizedString("Source", comment: "Search Lyrics panel: the results table's column naming where each result comes from")
                case .score: NSLocalizedString("Score", comment: "Search Lyrics panel: the results table's column with the score each result was ranked by")
                }
            }
        )
    }
}
