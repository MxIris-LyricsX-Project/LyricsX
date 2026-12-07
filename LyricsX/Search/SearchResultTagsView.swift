import AppKit
import LyricsXFoundation

/// One rounded tag beside the selected search result: a text, optionally led
/// by a source's colour dot and followed by a green bonus.
struct SearchResultTag: Equatable {
    var title: String
    var bonus: String?
    var dotColor: NSColor?
    /// Kept when the row runs out of room; the others drop out instead of
    /// being cut in half.
    var isEssential = false
}

extension SearchResultTag {
    /// The tags the panel shows for what the lyrics carry.
    static func tags(for features: LyricsSearchResultFeatures) -> [SearchResultTag] {
        var tags: [SearchResultTag] = []
        if features.contains(.wordTiming) {
            tags.append(SearchResultTag(title: NSLocalizedString(
                "Word Timing",
                comment: "Search Lyrics panel: tag on a result whose lyrics time each word or syllable"
            )))
        }
        if features.contains(.translation) {
            tags.append(SearchResultTag(title: NSLocalizedString(
                "Translated",
                comment: "Search Lyrics panel: tag on a result whose lyrics come with a translation"
            )))
        }
        return tags
    }
}

/// A row of `SearchResultTag`s.
final class SearchResultTagsView: NSView {
    private let tagsStackView = NSStackView()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        tagsStackView.orientation = .horizontal
        tagsStackView.spacing = 6
        // Low enough that a tag that does not fit is detached rather than
        // holding the row open: below required, where visibility priorities
        // do nothing; below dragging a window (510) or a split view divider
        // (490), which it would otherwise stop; below a split view item's
        // holding priority (250), which it would otherwise push aside.
        // Above the empty-width pull below (50), or it would drop every tag
        // it may.
        tagsStackView.setClippingResistancePriority(.defaultLow - 1, for: .horizontal)
        tagsStackView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(tagsStackView)
        NSLayoutConstraint.activate([
            tagsStackView.leadingAnchor.constraint(equalTo: leadingAnchor),
            tagsStackView.trailingAnchor.constraint(equalTo: trailingAnchor),
            tagsStackView.topAnchor.constraint(equalTo: topAnchor),
            tagsStackView.bottomAnchor.constraint(equalTo: bottomAnchor),
            // A tag's height, with or without tags in it.
            heightAnchor.constraint(equalToConstant: 20),
        ])
        // With no tags the stack has no width of its own; settle on none.
        let emptyWidthConstraint = widthAnchor.constraint(equalToConstant: 0)
        emptyWidthConstraint.priority = .fittingSizeCompression
        emptyWidthConstraint.isActive = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setTags(_ tags: [SearchResultTag]) {
        let tagViews = tags.map(SearchResultTagView.init(tag:))
        tagsStackView.setViews(tagViews, in: .leading)
        for (tag, tagView) in zip(tags, tagViews) {
            tagsStackView.setVisibilityPriority(tag.isEssential ? .mustHold : .detachOnlyIfNecessary, for: tagView)
        }
    }
}

/// One tag: a capsule filled with a faint label colour.
private final class SearchResultTagView: NSView {
    private let titleLabel = NSTextField(labelWithString: "")
    private let bonusLabel = NSTextField(labelWithString: "")
    private let dotView = SearchResultSourceDotView()

    init(tag: SearchResultTag) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 10

        titleLabel.stringValue = tag.title
        titleLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        titleLabel.textColor = .secondaryLabelColor
        bonusLabel.stringValue = tag.bonus ?? ""
        bonusLabel.font = .monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold)
        bonusLabel.textColor = .systemGreen
        bonusLabel.isHidden = tag.bonus == nil
        dotView.color = tag.dotColor
        dotView.isHidden = tag.dotColor == nil

        let contentStackView = NSStackView(views: [dotView, titleLabel, bonusLabel])
        contentStackView.orientation = .horizontal
        contentStackView.spacing = 4
        contentStackView.edgeInsets = NSEdgeInsets(top: 0, left: 8, bottom: 0, right: 8)
        contentStackView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(contentStackView)
        NSLayoutConstraint.activate([
            contentStackView.leadingAnchor.constraint(equalTo: leadingAnchor),
            contentStackView.trailingAnchor.constraint(equalTo: trailingAnchor),
            contentStackView.topAnchor.constraint(equalTo: topAnchor),
            contentStackView.bottomAnchor.constraint(equalTo: bottomAnchor),
            heightAnchor.constraint(equalToConstant: 20),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.07).cgColor
    }
}
