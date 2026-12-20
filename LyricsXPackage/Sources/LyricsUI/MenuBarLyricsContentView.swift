import AppKit

/// Manual-layout container for the menu bar lyrics status item.
///
/// Replaces an Auto Layout `NSStackView` inside `NSStatusBarButton`:
/// - Avoids Auto Layout constraint passes on every status-item refresh or
///   appearance flip.
/// - Physically removes hidden playback control buttons from the view
///   hierarchy (`removeFromSuperview()`) instead of leaving them hidden in
///   `NSStackView._subviews`, where AppKit's appearance propagation still
///   wakes their button visual provider.
/// - Passes hit tests outside mounted playback buttons straight through to
///   the hosting `NSStatusBarButton` so menu clicks and Cmd-drag work
///   natively.
public final class MenuBarLyricsContentView: NSView {
    public static let lyricsWidth: CGFloat = 183
    public static let lyricsHeight: CGFloat = 24
    public static let lyricsToControlsGap: CGFloat = 6
    public static let controlButtonSize: CGFloat = 24
    public static let controlSpacing: CGFloat = 4

    public static func requiredWidth(showsControls: Bool, controlButtonCount: Int = 3) -> CGFloat {
        guard showsControls, controlButtonCount > 0 else { return lyricsWidth }
        return lyricsWidth
            + lyricsToControlsGap
            + CGFloat(controlButtonCount) * controlButtonSize
            + CGFloat(controlButtonCount - 1) * controlSpacing
    }

    private let marqueeLabel: NSView
    private let controlButtons: [NSButton]

    public var showsControls: Bool {
        didSet {
            guard showsControls != oldValue else { return }
            syncControlButtonsHierarchy()
            needsLayout = true
        }
    }

    public init(marqueeLabel: NSView, controlButtons: [NSButton], showsControls: Bool) {
        self.marqueeLabel = marqueeLabel
        self.controlButtons = controlButtons
        self.showsControls = showsControls
        super.init(frame: .zero)
        autoresizingMask = [.width, .height]
        marqueeLabel.translatesAutoresizingMaskIntoConstraints = true
        addSubview(marqueeLabel)
        for controlButton in controlButtons {
            controlButton.translatesAutoresizingMaskIntoConstraints = true
        }
        syncControlButtonsHierarchy()
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func syncControlButtonsHierarchy() {
        if showsControls {
            for controlButton in controlButtons where controlButton.superview !== self {
                addSubview(controlButton)
            }
        } else {
            for controlButton in controlButtons where controlButton.superview != nil {
                controlButton.removeFromSuperview()
            }
        }
    }

    public override func layout() {
        super.layout()
        let lyricsOriginY = ((bounds.height - Self.lyricsHeight) * 0.5).rounded()
        marqueeLabel.frame = NSRect(
            x: 0,
            y: lyricsOriginY,
            width: Self.lyricsWidth,
            height: Self.lyricsHeight
        )
        guard showsControls else { return }
        let buttonOriginY = ((bounds.height - Self.controlButtonSize) * 0.5).rounded()
        var currentOriginX = Self.lyricsWidth + Self.lyricsToControlsGap
        for controlButton in controlButtons {
            controlButton.frame = NSRect(
                x: currentOriginX,
                y: buttonOriginY,
                width: Self.controlButtonSize,
                height: Self.controlButtonSize
            )
            currentOriginX += Self.controlButtonSize + Self.controlSpacing
        }
    }

    public override func hitTest(_ point: NSPoint) -> NSView? {
        guard showsControls, !isHidden else { return nil }
        let localPoint = superview.map { convert(point, from: $0) }
            ?? NSPoint(x: point.x - frame.origin.x, y: point.y - frame.origin.y)
        guard bounds.contains(localPoint) else { return nil }
        for controlButton in controlButtons where controlButton.superview === self {
            if let hitView = controlButton.hitTest(localPoint) {
                return hitView
            }
        }
        return nil
    }
}
