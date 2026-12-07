import AppKit
import LyricsXFoundation

/// What a search result row shows, worked out once per row from the lyrics.
struct SearchResultRowContent {
    var title: String
    var artist: String
    var source: String
    var sourceColor: NSColor?
    var score: LyricsSearchResultScoreText
}

extension LyricsProviders.ServiceID {
    /// The dot beside a result from this source.
    var searchResultDotColor: NSColor {
        switch self {
        case .qq: return .systemGreen
        case .kugou: return .systemBlue
        case .netease: return .systemRed
        case .musixmatch: return .systemOrange
        case .appleMusic: return .systemPink
        case .lrclib: return .systemGray
        }
    }
}

/// A small filled circle in a source's colour.
final class SearchResultSourceDotView: NSView {
    var color: NSColor? {
        didSet { needsDisplay = true }
    }

    /// On a selected row's accent fill a coloured dot can vanish — Kugou's
    /// blue on a blue selection — so it gets a white ring there.
    var isOnEmphasizedBackground = false {
        didSet { needsDisplay = true }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: 7),
            heightAnchor.constraint(equalToConstant: 7),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let color else { return }
        let path = NSBezierPath(ovalIn: bounds.insetBy(dx: 0.5, dy: 0.5))
        color.setFill()
        path.fill()
        if isOnEmphasizedBackground {
            NSColor.alternateSelectedControlTextColor.setStroke()
            path.lineWidth = 1
            path.stroke()
        }
    }
}

/// How prominent a label in a result row is. Labels in these cells take the
/// selected row's emphasized style themselves: `NSTableCellView` hands its
/// background style only to its `textField` and `imageView` outlets, which
/// these cells leave unset.
enum SearchResultTextRole {
    case primary
    case secondary

    func color(on backgroundStyle: NSView.BackgroundStyle) -> NSColor {
        switch (self, backgroundStyle) {
        case (.primary, .emphasized):
            return .alternateSelectedControlTextColor
        case (.secondary, .emphasized):
            return NSColor.alternateSelectedControlTextColor.withAlphaComponent(0.75)
        case (.primary, _):
            return .labelColor
        case (.secondary, _):
            return .secondaryLabelColor
        }
    }

    /// The green the boosts' part of a score is drawn in.
    static func bonusColor(on backgroundStyle: NSView.BackgroundStyle) -> NSColor {
        backgroundStyle == .emphasized ? .alternateSelectedControlTextColor : .systemGreen
    }
}

@MainActor
func makeSearchResultLabel(font: NSFont = .systemFont(ofSize: NSFont.systemFontSize)) -> NSTextField {
    let label = NSTextField(labelWithString: "")
    // A truncated title or artist shows in full on hover, as the cell-based
    // table did: in a view-based one each label has to ask for it.
    label.allowsExpansionToolTips = true
    label.font = font
    label.lineBreakMode = .byTruncatingTail
    label.translatesAutoresizingMaskIntoConstraints = false
    label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    return label
}

// MARK: - Stacked layout columns

/// The Title and Artist columns: one line of text.
final class SearchResultTextCellView: NSTableCellView {
    private let contentLabel = makeSearchResultLabel()
    private var role: SearchResultTextRole = .primary

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        addSubview(contentLabel)
        NSLayoutConstraint.activate([
            contentLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            contentLabel.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -2),
            contentLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(text: String, role: SearchResultTextRole) {
        contentLabel.stringValue = text
        self.role = role
        contentLabel.textColor = role.color(on: backgroundStyle)
    }

    override var backgroundStyle: NSView.BackgroundStyle {
        didSet { contentLabel.textColor = role.color(on: backgroundStyle) }
    }
}

/// The Source column: the source's dot, then its name.
final class SearchResultSourceCellView: NSTableCellView {
    private let dotView = SearchResultSourceDotView()
    private let sourceLabel = makeSearchResultLabel(font: .systemFont(ofSize: NSFont.smallSystemFontSize + 1))

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        addSubview(dotView)
        addSubview(sourceLabel)
        NSLayoutConstraint.activate([
            dotView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            dotView.centerYAnchor.constraint(equalTo: centerYAnchor),
            sourceLabel.leadingAnchor.constraint(equalTo: dotView.trailingAnchor, constant: 5),
            sourceLabel.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -2),
            sourceLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(with content: SearchResultRowContent) {
        sourceLabel.stringValue = content.source
        dotView.color = content.sourceColor
        sourceLabel.textColor = SearchResultTextRole.secondary.color(on: backgroundStyle)
    }

    override var backgroundStyle: NSView.BackgroundStyle {
        didSet {
            sourceLabel.textColor = SearchResultTextRole.secondary.color(on: backgroundStyle)
            dotView.isOnEmphasizedBackground = backgroundStyle == .emphasized
        }
    }
}

/// The Score column: the score, then the boosts' part of it in green.
final class SearchResultScoreCellView: NSTableCellView {
    private let scoreLabel = makeSearchResultLabel(font: .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular))
    private let bonusLabel = makeSearchResultLabel(font: .monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold))

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        addSubview(scoreLabel)
        addSubview(bonusLabel)
        // Below required: a column dragged narrower truncates the bonus
        // rather than breaking the constraints.
        bonusLabel.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
        scoreLabel.setContentCompressionResistancePriority(.defaultHigh + 1, for: .horizontal)
        // The bonus keeps a slot as wide as one, empty or not, so the scores
        // line up down the column: the width a label of the same font asks
        // for — its cell's padding included — to show "+0.00".
        let bonusSlotWidth = makeSearchResultLabel(font: bonusLabel.font ?? .monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold))
            .then { $0.stringValue = "+0.00" }
            .intrinsicContentSize.width
        let bonusSlotConstraint = bonusLabel.widthAnchor.constraint(equalToConstant: bonusSlotWidth)
        bonusSlotConstraint.priority = .defaultHigh
        NSLayoutConstraint.activate([
            bonusSlotConstraint,
            bonusLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            bonusLabel.firstBaselineAnchor.constraint(equalTo: scoreLabel.firstBaselineAnchor),
            scoreLabel.trailingAnchor.constraint(equalTo: bonusLabel.leadingAnchor, constant: -4),
            scoreLabel.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 2),
            scoreLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(with content: SearchResultRowContent) {
        scoreLabel.stringValue = content.score.score
        bonusLabel.stringValue = content.score.bonus ?? ""
        applyColors()
    }

    override var backgroundStyle: NSView.BackgroundStyle {
        didSet { applyColors() }
    }

    private func applyColors() {
        scoreLabel.textColor = SearchResultTextRole.primary.color(on: backgroundStyle)
        bonusLabel.textColor = SearchResultTextRole.bonusColor(on: backgroundStyle)
    }
}
