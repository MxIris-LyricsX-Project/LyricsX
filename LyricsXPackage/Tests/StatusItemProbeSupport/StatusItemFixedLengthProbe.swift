import AppKit
import LyricsKit
import LyricsPolicies
import LyricsUI

/// Result of mounting `MenuBarLyricsContentView` in a real fixed-length
/// `NSStatusItem` inside the bundled probe host.
package struct StatusItemFixedLengthReport: Codable, Sendable {
    package var buttonIsFlipped: Bool
    package var lyricsOnlyButtonWidth: Double
    package var lyricsOnlyButtonHeight: Double
    package var lyricsOnlySubviewCount: Int
    package var lyricsAreaHitIsButtonWhenHidden: Bool
    package var withControlsButtonWidth: Double
    package var withControlsButtonHeight: Double
    package var withControlsSubviewCount: Int
    package var lyricsAreaHitIsButtonWhenShown: Bool
    package var controlButtonHitsMatched: Bool
    package var drawsDuringIdempotentRefreshAndAnimation: Int
    package var karaokeMoveCount: Int
    package var problem: String?
}

/// Exercises the exact fixed-length status item wiring used by
/// `MenuBarLyricsController`: setting positive `statusItem.length` without
/// manually overriding `button.frame`, hosting `MenuBarLyricsContentView`,
/// verifying flipped `NSStatusBarButton` hit-testing, and checking that
/// repeated idempotent layout refreshes plus karaoke animation trigger zero
/// view-level redraws.
@available(macOS 26, *)
@MainActor
package final class StatusItemFixedLengthProbe {
    private static var activeProbe: StatusItemFixedLengthProbe?

    private let text: String
    private let settleSeconds: Double
    private let measuredSeconds: Double
    private let completion: (StatusItemFixedLengthReport) -> Void

    private var statusItem: NSStatusItem?
    private var marqueeLabel: MenuBarMarqueeLabel?
    private var contentView: MenuBarLyricsContentView?
    private var controlButtons: [NSButton] = []
    private let drawTally = DrawTally()

    private var buttonIsFlipped = false
    private var lyricsOnlyButtonWidth: Double = 0
    private var lyricsOnlyButtonHeight: Double = 0
    private var lyricsOnlySubviewCount = 0
    private var lyricsAreaHitIsButtonWhenHidden = false
    private var withControlsButtonWidth: Double = 0
    private var withControlsButtonHeight: Double = 0
    private var withControlsSubviewCount = 0
    private var lyricsAreaHitIsButtonWhenShown = false
    private var controlButtonHitsMatched = false

    private init(
        text: String,
        settleSeconds: Double,
        measuredSeconds: Double,
        completion: @escaping (StatusItemFixedLengthReport) -> Void
    ) {
        self.text = text
        self.settleSeconds = settleSeconds
        self.measuredSeconds = measuredSeconds
        self.completion = completion
    }

    package static func run(
        text: String,
        settleSeconds: Double,
        measuredSeconds: Double,
        completion: @escaping (StatusItemFixedLengthReport) -> Void
    ) {
        let probe = StatusItemFixedLengthProbe(
            text: text,
            settleSeconds: settleSeconds,
            measuredSeconds: measuredSeconds,
            completion: completion
        )
        activeProbe = probe
        probe.start()
    }

    private func start() {
        let lyricsOnlyWidth = MenuBarLyricsContentView.requiredWidth(showsControls: false)
        let statusItem = NSStatusBar.system.statusItem(withLength: lyricsOnlyWidth)
        guard let button = statusItem.button else {
            NSStatusBar.system.removeStatusItem(statusItem)
            finish(problem: "statusItem.button was nil")
            return
        }
        self.statusItem = statusItem
        button.title = ""
        button.image = nil

        let label = MenuBarMarqueeLabel(frame: .zero)
        label.setStringValue(text, lineDisplayTime: 5)
        label.drawingObserver = { [weak drawTally] in
            drawTally?.recordDraw(source: "menuBarMarqueeLabel")
        }
        label.sungWidthObserver = { [weak drawTally] width in
            if let width {
                drawTally?.recordPosition(width)
            }
        }
        marqueeLabel = label

        let buttons = ["backward.end.fill", "play.fill", "forward.end.fill"].map { symbolName in
            makePlaybackControlButton(symbolName: symbolName, drawTally: drawTally)
        }
        controlButtons = buttons

        let contentView = MenuBarLyricsContentView(
            marqueeLabel: label,
            controlButtons: buttons,
            showsControls: false
        )
        self.contentView = contentView

        applyIdempotentLayout(showsControls: false)
        buttonIsFlipped = button.isFlipped
        lyricsOnlyButtonWidth = Double(button.bounds.width)
        lyricsOnlyButtonHeight = Double(button.bounds.height)
        lyricsOnlySubviewCount = contentView.subviews.count
        lyricsAreaHitIsButtonWhenHidden = hitView(on: button, atLocalPoint: NSPoint(x: 90, y: button.bounds.midY)) === button

        applyIdempotentLayout(showsControls: true)
        withControlsButtonWidth = Double(button.bounds.width)
        withControlsButtonHeight = Double(button.bounds.height)
        withControlsSubviewCount = contentView.subviews.count
        lyricsAreaHitIsButtonWhenShown = hitView(on: button, atLocalPoint: NSPoint(x: 90, y: button.bounds.midY)) === button
        let buttonCentersX: [CGFloat] = [201, 229, 257]
        controlButtonHitsMatched = zip(buttons, buttonCentersX).allSatisfy { expectedButton, centerX in
            hitView(on: button, atLocalPoint: NSPoint(x: centerX, y: button.bounds.midY)) === expectedButton
        }

        Timer.scheduledTimer(withTimeInterval: settleSeconds, repeats: false) { _ in
            MainActor.assumeIsolated { self.beginMeasuring() }
        }
    }

    private func applyIdempotentLayout(showsControls: Bool) {
        guard let statusItem, let button = statusItem.button, let contentView else { return }
        let targetWidth = MenuBarLyricsContentView.requiredWidth(showsControls: showsControls)
        let lengthChanged = abs(statusItem.length - targetWidth) > 0.01
        if lengthChanged {
            statusItem.length = targetWidth
        }

        let controlsChanged = contentView.showsControls != showsControls
        if controlsChanged {
            contentView.showsControls = showsControls
        }

        let wasAttached = contentView.superview === button
        if !wasAttached {
            contentView.frame = button.bounds
            button.addSubview(contentView)
        } else if contentView.frame != button.bounds {
            contentView.frame = button.bounds
        }

        if !wasAttached || controlsChanged || lengthChanged {
            contentView.layoutSubtreeIfNeeded()
        }
    }

    private func hitView(on button: NSStatusBarButton, atLocalPoint localPoint: NSPoint) -> NSView? {
        let superviewPoint = button.superview.map { button.convert(localPoint, to: $0) }
            ?? NSPoint(x: button.frame.origin.x + localPoint.x, y: button.frame.origin.y + localPoint.y)
        return button.hitTest(superviewPoint)
    }

    private func beginMeasuring() {
        drawTally.reset()

        // Simulate five app-activation notifications running idempotent layout.
        for _ in 0 ..< 5 {
            applyIdempotentLayout(showsControls: true)
        }

        // Advance karaoke progress across multiple ticks so animation is
        // exercised even when the host display is asleep and CADisplayLink
        // pauses vsync callbacks.
        let characterCount = text.count
        if characterCount > 0, let marqueeLabel {
            let secondsPerCharacter = measuredSeconds / Double(characterCount)
            let tags = (0 ..< characterCount).map { index in
                LyricsLine.Attachments.InlineTimeTag.Tag(index: index, time: Double(index) * secondsPerCharacter)
            }
            let timeTag = LyricsLine.Attachments.InlineTimeTag(tags: tags, duration: measuredSeconds)
            if let timing = KaraokeLineTiming(lineStart: 0, characterCount: characterCount, timeTag: timeTag) {
                marqueeLabel.setKaraokeTiming(timing, lyricsTime: 0)
                marqueeLabel.setKaraokeTiming(timing, lyricsTime: measuredSeconds * 0.35)
                marqueeLabel.setKaraokeTiming(timing, lyricsTime: measuredSeconds * 0.7)
            }
        }

        Timer.scheduledTimer(withTimeInterval: measuredSeconds, repeats: false) { _ in
            MainActor.assumeIsolated { self.finish(problem: nil) }
        }
    }

    private func finish(problem: String?) {
        if let statusItem {
            NSStatusBar.system.removeStatusItem(statusItem)
            self.statusItem = nil
        }
        let report = StatusItemFixedLengthReport(
            buttonIsFlipped: buttonIsFlipped,
            lyricsOnlyButtonWidth: lyricsOnlyButtonWidth,
            lyricsOnlyButtonHeight: lyricsOnlyButtonHeight,
            lyricsOnlySubviewCount: lyricsOnlySubviewCount,
            lyricsAreaHitIsButtonWhenHidden: lyricsAreaHitIsButtonWhenHidden,
            withControlsButtonWidth: withControlsButtonWidth,
            withControlsButtonHeight: withControlsButtonHeight,
            withControlsSubviewCount: withControlsSubviewCount,
            lyricsAreaHitIsButtonWhenShown: lyricsAreaHitIsButtonWhenShown,
            controlButtonHitsMatched: controlButtonHitsMatched,
            drawsDuringIdempotentRefreshAndAnimation: drawTally.totalDrawCount,
            karaokeMoveCount: drawTally.positionUpdates.count,
            problem: problem
        )
        Self.activeProbe = nil
        completion(report)
    }
}
