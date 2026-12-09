import AppKit
import LyricsXFoundation
import SnapKit
import UIFoundation

/// The results in the window's sidebar, under the two search fields; the
/// selected result's cover, names, tags and preview beside them; Apply in the
/// toolbar. No search button: Return in either field searches.
///
/// The sidebar is `NSSplitViewController`'s own, so it looks the way the
/// system draws sidebars on each release — floating glass on macOS 26, the
/// classic sidebar before it — rather than an imitation of one of them.
@MainActor
enum SearchLyricsSplitLayout {
    static let defaultContentSize = NSSize(width: 880, height: 700)
    static let minimumContentSize = NSSize(width: 720, height: 520)

    /// Embeds a split view controller in `viewController`, filling its view.
    static func install(_ controls: SearchLyricsPanelControls, in viewController: NSViewController) {
        configureResultsTable(controls.resultsTableView)

        let splitViewController = NSSplitViewController()
        let sidebarItem = NSSplitViewItem(sidebarWithViewController: SearchLyricsPaneViewController(contentView: makeSidebar(controls)))
        sidebarItem.minimumThickness = 260
        sidebarItem.maximumThickness = 420
        sidebarItem.canCollapse = false
        let detailItem = NSSplitViewItem(viewController: SearchLyricsPaneViewController(contentView: makeDetail(controls)))
        detailItem.minimumThickness = 420
        splitViewController.addSplitViewItem(sidebarItem)
        splitViewController.addSplitViewItem(detailItem)

        viewController.addChild(splitViewController)
        viewController.view.addSubview(splitViewController.view)
        splitViewController.view.snp.makeConstraints { make in
            make.edges.equalToSuperview()
        }
    }

    static func makeToolbar(for controls: SearchLyricsPanelControls) -> NSToolbar {
        // A toolbar's own size, not the bottom bar's large one.
        controls.applyButton.controlSize = .regular
        let toolbar = NSToolbar("SearchLyricsPanel.Split", allowsUserCustomization: false) {
            NSToolbar.box.sidebarTrackingSeparator
            NSToolbar.box.flexibleSpace
            NSToolbar.Button(NSToolbarItem.Identifier("SearchLyricsPanel.Apply"), button: controls.applyButton)
                .label(controls.applyButton.title)
        }
        toolbar.displayMode = .iconOnly
        return toolbar
    }

    private static func makeSidebar(_ controls: SearchLyricsPanelControls) -> NSView {
        let sidebarView = NSView()
        let resultsHeader = NSStackView(views: [controls.resultCountLabel, controls.progressIndicator])
        resultsHeader.orientation = .horizontal
        resultsHeader.spacing = 6

        sidebarView.addSubview(controls.titleField)
        sidebarView.addSubview(controls.artistField)
        sidebarView.addSubview(resultsHeader)
        sidebarView.addSubview(controls.resultsScrollView)

        // Below the toolbar the sidebar runs up under.
        controls.titleField.snp.makeConstraints { make in
            make.top.equalTo(sidebarView.safeAreaLayoutGuide.snp.top).offset(6)
            make.leading.trailing.equalToSuperview().inset(12)
        }
        controls.artistField.snp.makeConstraints { make in
            make.top.equalTo(controls.titleField.snp.bottom).offset(8)
            make.leading.trailing.equalTo(controls.titleField)
        }
        resultsHeader.snp.makeConstraints { make in
            make.top.equalTo(controls.artistField.snp.bottom).offset(14)
            make.leading.equalToSuperview().offset(18)
            make.trailing.lessThanOrEqualToSuperview().inset(18)
            make.height.equalTo(16)
        }
        controls.resultsScrollView.snp.makeConstraints { make in
            make.top.equalTo(resultsHeader.snp.bottom).offset(4)
            make.leading.trailing.bottom.equalToSuperview()
        }
        return sidebarView
    }

    private static func makeDetail(_ controls: SearchLyricsPanelControls) -> NSView {
        let detailView = NSView()
        let nameStackView = NSStackView(views: [controls.selectedTitleLabel, controls.selectedArtistLabel, controls.tagsView])
        nameStackView.orientation = .vertical
        nameStackView.alignment = .leading
        nameStackView.spacing = 4
        // Below the labels' compression resistance (250): a leading-aligned
        // vertical stack pulls every arranged view's trailing edge in with
        // its own hugging, and a tie would squeeze a long title to the width
        // of the artist under it.
        nameStackView.setHuggingPriority(.defaultLow - 2, for: .horizontal)
        nameStackView.setCustomSpacing(10, after: controls.selectedArtistLabel)
        let divider = NSBox()
        divider.boxType = .separator

        detailView.addSubview(controls.artworkView)
        detailView.addSubview(nameStackView)
        detailView.addSubview(divider)
        detailView.addSubview(controls.lyricsPreviewView)
        detailView.addSubview(controls.previewPlaceholderLabel)
        detailView.addSubview(controls.previewCaptionLabel)

        controls.artworkView.cornerRadius = 10
        controls.artworkView.snp.makeConstraints { make in
            make.top.equalTo(detailView.safeAreaLayoutGuide.snp.top).offset(6)
            make.leading.equalToSuperview().offset(28)
            make.width.equalTo(96)
        }
        nameStackView.snp.makeConstraints { make in
            make.centerY.equalTo(controls.artworkView)
            make.leading.equalTo(controls.artworkView.snp.trailing).offset(18)
            make.trailing.lessThanOrEqualToSuperview().inset(28)
        }
        divider.snp.makeConstraints { make in
            make.top.equalTo(controls.artworkView.snp.bottom).offset(18)
            make.leading.trailing.equalToSuperview().inset(28)
        }
        controls.lyricsPreviewView.snp.makeConstraints { make in
            make.top.equalTo(divider.snp.bottom).offset(4)
            make.leading.trailing.equalToSuperview().inset(20)
            // The preview's edge fades and centring divide by its height.
            make.height.greaterThanOrEqualTo(200)
        }
        controls.previewPlaceholderLabel.snp.makeConstraints { make in
            make.center.equalTo(controls.lyricsPreviewView)
            make.leading.greaterThanOrEqualTo(controls.lyricsPreviewView).offset(20)
        }
        controls.previewCaptionLabel.snp.makeConstraints { make in
            make.top.equalTo(controls.lyricsPreviewView.snp.bottom).offset(4)
            make.centerX.equalToSuperview()
            make.leading.greaterThanOrEqualToSuperview().offset(20)
            make.bottom.equalToSuperview().inset(12)
        }
        return detailView
    }

    private static func configureResultsTable(_ tableView: NSTableView) {
        tableView.style = .sourceList
        tableView.headerView = nil
        // Custom, or a source list sizes its rows itself and ignores rowHeight.
        tableView.rowSizeStyle = .custom
        tableView.rowHeight = 44
        tableView.intercellSpacing = NSSize(width: 0, height: 2)
        tableView.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        let column = NSTableColumn(identifier: .searchResultColumnSummary)
        column.isEditable = false
        tableView.addTableColumn(column)
    }
}

/// A split view item's controller: it only hosts the view a layout built.
final class SearchLyricsPaneViewController: NSViewController {
    private let contentView: NSView

    init(contentView: NSView) {
        self.contentView = contentView
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadView() {
        view = contentView
    }
}
