import AppKit
import CoreText
import LyricsPolicies
import QuartzCore

/// The menu bar's lyric line, rendered with `CALayer` sublayers instead of an
/// `NSTextField` or per-frame `NSView` redraws.
///
/// Since macOS 26 a status item uses a dual-track scene architecture: the
/// active display composites the live `CAContext` of the app's
/// `NSStatusBarWindow.contentView` directly on the GPU, while background
/// replicant snapshots serve inactive displays and transitions. AppKit only
/// schedules replicant recaptures when a view posts
/// `NSViewNeedsDisplayInRectNotification` or geometry-change notifications —
/// it does not observe `CALayer` property mutations.
///
/// This control draws its cached text bitmaps using `MenuBarMarqueeLabelCell`
/// (an `NSTextFieldCell` configured identically to `MarqueeLabel`'s field so
/// its appearance is pixel-identical), hosts them inside five passive
/// `CALayer` sublayers, and opts into `wantsUpdateLayer = true`. Per-frame
/// scroll and karaoke progress ticks update only sublayer geometry (and lazily
/// populate the sung bitmap) with implicit actions disabled and **without**
/// setting `needsDisplay = true`. Low-frequency events — changing the lyric
/// line, changing the sung color, resizing, backing-scale changes, pausing
/// mid-line, or disabling karaoke progress — dirty the view once so background
/// replicant snapshots stay in sync.
///
/// Only macOS 26 and later need it, so that is all it supports.
@available(macOS 26, *)
public final class MenuBarMarqueeLabel: NSControl {
    public override class var cellClass: AnyClass? {
        get { MenuBarMarqueeLabelCell.self }
        set {}
    }

    public override var wantsUpdateLayer: Bool {
        true
    }

    /// Fixed-size control inside the status bar: returning no intrinsic metric
    /// prevents Auto Layout (when hosted in layout containers such as probes)
    /// from consulting `NSTextFieldCell.cellSizeForBounds:`.
    public override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: NSView.noIntrinsicMetric)
    }

    /// What MarqueeLabel's animation reaches on a 60 Hz display, where it
    /// moves its field one whole point per frame. Thirty looked visibly
    /// choppy; following a 120 Hz display doubles the frame rate for motion
    /// few would tell apart.
    public static let defaultMaximumScrollFramesPerSecond: Double = 60

    /// The most frames a second a scrolling line, or its karaoke progress,
    /// moves at; zero or less means `defaultMaximumScrollFramesPerSecond`,
    /// and anything above the display's refresh rate follows the display.
    public var maximumScrollFramesPerSecond: Double = 0 {
        didSet {
            if maximumScrollFramesPerSecond != oldValue {
                updateMotion()
            }
        }
    }

    private static let fallbackLineDisplayTime: TimeInterval = 5

    /// How far a lyrics time given again for the same line may be from the
    /// view's own clock and still be taken as the same moment. The
    /// controller re-sends the line on every app activation with a position
    /// freshly read from the player, which wobbles by a few hundredths;
    /// re-anchoring on that wobble restarted the display link and nudged
    /// the edge back and forth. A pause, a resume or a jump moves further.
    private static let karaokeReanchorTolerance: TimeInterval = 0.1

    /// The colour the sung part of a line is drawn in; `nil`, the default,
    /// follows the system accent colour.
    public var sungTextColor: NSColor? {
        didSet {
            guard sungTextColor != oldValue else { return }
            discardSungBitmaps()
        }
    }

    private var resolvedSungTextColor: NSColor {
        sungTextColor ?? .controlAccentColor
    }

    private struct BitmapKey: Hashable {
        let appearanceName: NSAppearance.Name
        let scale: CGFloat
        let colorSpaceName: String
        /// Drawn in `resolvedSungTextColor` rather than the cell's own colour.
        let isSung: Bool
    }

    private let textContainerLayer = MenuBarMarqueeLabel.makePassiveLayer()
    private let sungClipLayer = MenuBarMarqueeLabel.makePassiveLayer(masksToBounds: true)
    private let sungImageLayer = MenuBarMarqueeLabel.makePassiveLayer()
    private let unsungClipLayer = MenuBarMarqueeLabel.makePassiveLayer(anchorPoint: CGPoint(x: 1, y: 0), masksToBounds: true)
    private let unsungImageLayer = MenuBarMarqueeLabel.makePassiveLayer()

    private var appliedUnsungBitmapKey: BitmapKey?
    private var appliedSungBitmapKey: BitmapKey?

    private var lineDisplayTime = MenuBarMarqueeLabel.fallbackLineDisplayTime
    /// What MarqueeLabel's `sizeToFit` makes its field for the current line.
    package private(set) var fieldSize = NSSize.zero
    /// One bitmap per appearance: replicant snapshots flip the appearance and
    /// back, so a single entry would be re-rendered twice per snapshot. A
    /// line with karaoke progress keeps a sung one per appearance as well.
    private var cachedBitmaps: [BitmapKey: CGImage] = [:]

    private var lineStartTime: CFTimeInterval = 0
    private var pausedTime: CFTimeInterval?
    private var isScreenAsleep = false
    /// Wakes the view when the line, or its karaoke progress, starts moving.
    private var restTimer: Timer?
    /// Moves the line and its karaoke progress, in step with the screen's
    /// refresh, while either is moving.
    private var displayLink: CADisplayLink?
    /// Each observer with the centre it was added to.
    private var notificationObservers: [(notificationCenter: NotificationCenter, observer: NSObjectProtocol)] = []

    private var karaokeTiming: KaraokeLineTiming?
    /// The lyrics time `setKaraokeTiming(_:lyricsTime:)` was last given, and
    /// the clock's time then — or, while paused, the time playback paused.
    private var karaokeAnchorLyricsTime: TimeInterval = 0
    private var karaokeAnchorClockTime: CFTimeInterval = 0

    /// Where the text's frame starts while a line wider than the view is
    /// scrolling: zero at rest, negative while moving.
    package private(set) var scrollPosition: CGFloat = 0 {
        didSet {
            if scrollPosition != oldValue {
                updateLayerGeometry()
                scrollPositionObserver?(scrollPosition)
            }
        }
    }

    /// How far into the text's frame the sung part reaches, in whole device
    /// pixels; `nil` when the line shows no karaoke progress.
    package private(set) var sungWidth: CGFloat? {
        didSet {
            if sungWidth != oldValue {
                if let sungWidth, sungWidth > 0 {
                    updateLayerContents()
                }
                updateLayerGeometry()
                sungWidthObserver?(sungWidth)
            }
        }
    }

    /// Where each character of the current line starts in the text's frame,
    /// and finally where its last one ends: the karaoke progress after `n`
    /// characters reaches `characterBoundaries[n]`.
    package private(set) var characterBoundaries: [CGFloat] = []

    /// The clock the scroll and karaoke timing read. Probes replace it to
    /// place the line at an exact moment.
    package var clock: () -> CFTimeInterval = CACurrentMediaTime

    /// Called on every `updateLayer()`. Probes count view-level display passes
    /// with it.
    package var drawingObserver: (() -> Void)?

    /// Called whenever `needsDisplay = true` or a non-empty `setNeedsDisplay(_:)`
    /// is requested on this view. Unit tests verify per-frame ticks never
    /// invalidate the view.
    package var displayInvalidationObserver: (() -> Void)?
    private var isReportingDisplayInvalidation = false

    /// Called whenever the scroll position changes. Probes measure the motion
    /// with it.
    package var scrollPositionObserver: ((CGFloat) -> Void)?

    /// Called whenever the sung width changes. Probes measure the karaoke
    /// progress with it.
    package var sungWidthObserver: ((CGFloat?) -> Void)?

    /// Called whenever the view re-evaluates its motion, which stops and
    /// restarts its display link or timer. Probes count with it.
    package var motionUpdateObserver: (() -> Void)?

    public override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        clipsToBounds = true
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        ensureLayerHierarchy()
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override var needsDisplay: Bool {
        get { super.needsDisplay }
        set {
            if newValue, !isReportingDisplayInvalidation {
                isReportingDisplayInvalidation = true
                defer { isReportingDisplayInvalidation = false }
                displayInvalidationObserver?()
                super.needsDisplay = newValue
                return
            }
            super.needsDisplay = newValue
        }
    }

    public override func setNeedsDisplay(_ invalidRect: NSRect) {
        if !invalidRect.isEmpty, !isReportingDisplayInvalidation {
            isReportingDisplayInvalidation = true
            defer { isReportingDisplayInvalidation = false }
            displayInvalidationObserver?()
            super.setNeedsDisplay(invalidRect)
            return
        }
        super.setNeedsDisplay(invalidRect)
    }

    /// Setting it shows a new line for the current line's duration; see
    /// `setStringValue(_:lineDisplayTime:)`.
    public override var stringValue: String {
        get { super.stringValue }
        set { setStringValue(newValue, lineDisplayTime: lineDisplayTime) }
    }

    /// Shows `value` for a line that lasts `lineDisplayTime` seconds.
    ///
    /// An empty `value` is ignored and the previous line stays, as with
    /// MarqueeLabel. Calling again with the same line and duration does not
    /// restart its scrolling — the controller re-sends the current line
    /// whenever another app becomes active. A new `value` drops the karaoke
    /// progress, which belonged to the line before.
    public func setStringValue(_ value: String, lineDisplayTime: TimeInterval) {
        guard !value.isEmpty else { return }
        let duration = lineDisplayTime.isFinite && lineDisplayTime > 0 ? lineDisplayTime : Self.fallbackLineDisplayTime
        guard value != super.stringValue || duration != self.lineDisplayTime else { return }
        if value != super.stringValue {
            karaokeTiming = nil
        }
        super.stringValue = value
        self.lineDisplayTime = duration
        setAccessibilityValue(value)
        updateFieldSize()
        restartLine()
        updateMotion()
        updateLayerContents()
        updateLayerGeometry()
        needsDisplay = true
    }

    /// Shows the karaoke progress of the current line: `timing` as it stands
    /// at `lyricsTime`, the playback position at this moment with the lyrics'
    /// offset applied. `nil` shows the line without progress.
    ///
    /// The progress then moves on with the view's own clock, and stops while
    /// playback is paused; call again whenever playback jumps. A timing for
    /// a different line than the one before — the same text sung again —
    /// also starts the line's scrolling over, or the progress of a long line
    /// would begin past the view's leading edge.
    public func setKaraokeTiming(_ timing: KaraokeLineTiming?, lyricsTime: TimeInterval) {
        // The controller sends the line again on every app activation, with
        // the switch off too: no progress then and now, or the same progress
        // at the moment the clock already shows, changes nothing, and must
        // not restart a scrolling line's display link.
        guard timing != nil || karaokeTiming != nil else { return }
        if let karaokeTiming, timing == karaokeTiming,
           abs(lyricsTime - currentLyricsTime) < Self.karaokeReanchorTolerance {
            return
        }
        let isDifferentKaraokeLine: Bool
        if let previousTiming = karaokeTiming, let timing, previousTiming != timing {
            restartLine()
            isDifferentKaraokeLine = true
        } else {
            isDifferentKaraokeLine = false
        }
        karaokeTiming = timing
        karaokeAnchorLyricsTime = lyricsTime.isFinite ? lyricsTime : 0
        karaokeAnchorClockTime = pausedTime ?? clock()
        updateMotion()
        if timing == nil || pausedTime != nil || isDifferentKaraokeLine {
            needsDisplay = true
        }
    }

    /// Freezes a scrolling line and its karaoke progress while playback is
    /// paused, and resumes them from the same place.
    public func setPlaybackPaused(_ isPaused: Bool) {
        let didTransitionToPaused = isPaused && pausedTime == nil
        if didTransitionToPaused {
            pausedTime = clock()
        } else if !isPaused, let pausedTime {
            let pauseDuration = clock() - pausedTime
            lineStartTime += pauseDuration
            karaokeAnchorClockTime += pauseDuration
            self.pausedTime = nil
        }
        updateMotion()
        if didTransitionToPaused, !stringValue.isEmpty, scrollPosition != 0 || (sungWidth ?? 0) > 0 {
            needsDisplay = true
        }
    }

    /// Starts the line's scroll timing from now.
    private func restartLine() {
        lineStartTime = clock()
        if pausedTime != nil {
            pausedTime = lineStartTime
        }
    }

    // MARK: - Layout

    public override func setFrameSize(_ newSize: NSSize) {
        guard newSize != frame.size else { return }
        super.setFrameSize(newSize)
        updateMotion()
        updateLayerGeometry()
        needsDisplay = true
    }

    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            stopObservingNotifications()
        } else {
            startObservingNotifications()
            ensureLayerHierarchy()
            updateLayerContents()
            updateLayerGeometry()
        }
        updateMotion()
    }

    public override func viewDidHide() {
        super.viewDidHide()
        updateMotion()
    }

    public override func viewDidUnhide() {
        super.viewDidUnhide()
        updateMotion()
    }

    public override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        // The field size is aligned to the old screen's pixels.
        updateFieldSize()
        updateMotion()
        updateLayerContents()
        updateLayerGeometry()
        needsDisplay = true
    }

    public override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        // Update sublayer contents silently — never set `needsDisplay = true`
        // here, because replicant capture flips the appearance back and forth
        // and re-dirtying would start an endless snapshot loop.
        ensureLayerHierarchy()
        updateLayerContents()
    }

    /// Clicks belong to the status item's button, which tracks its menu.
    public override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    // MARK: - Layer Rendering

    public override func updateLayer() {
        drawingObserver?()
        ensureLayerHierarchy()
        updateLayerContents()
        updateLayerGeometry()
    }

    private static func makePassiveLayer(
        anchorPoint: CGPoint = .zero,
        masksToBounds: Bool = false
    ) -> CALayer {
        let passiveLayer = CALayer()
        passiveLayer.masksToBounds = masksToBounds
        passiveLayer.anchorPoint = anchorPoint
        passiveLayer.contentsGravity = .resize
        passiveLayer.minificationFilter = .nearest
        passiveLayer.magnificationFilter = .nearest
        passiveLayer.edgeAntialiasingMask = []
        passiveLayer.actions = [
            "bounds": NSNull(),
            "position": NSNull(),
            "contents": NSNull(),
            "contentsScale": NSNull(),
            "hidden": NSNull(),
            "sublayers": NSNull(),
            "frame": NSNull(),
        ]
        return passiveLayer
    }

    private func ensureLayerHierarchy() {
        guard let hostLayer = layer else { return }
        if sungImageLayer.superlayer !== sungClipLayer {
            sungClipLayer.addSublayer(sungImageLayer)
        }
        if unsungImageLayer.superlayer !== unsungClipLayer {
            unsungClipLayer.addSublayer(unsungImageLayer)
        }
        if sungClipLayer.superlayer !== textContainerLayer {
            textContainerLayer.addSublayer(sungClipLayer)
        }
        if unsungClipLayer.superlayer !== textContainerLayer {
            textContainerLayer.addSublayer(unsungClipLayer)
        }
        if textContainerLayer.superlayer !== hostLayer {
            hostLayer.addSublayer(textContainerLayer)
        }
    }

    private func updateLayerContents() {
        ensureLayerHierarchy()
        guard !stringValue.isEmpty else {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            unsungImageLayer.contents = nil
            sungImageLayer.contents = nil
            CATransaction.commit()
            appliedUnsungBitmapKey = nil
            appliedSungBitmapKey = nil
            return
        }

        let scale = currentBackingScaleFactor
        let colorSpace = window?.colorSpace?.cgColorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!
        let appearance = effectiveAppearance
        let colorSpaceName = (colorSpace.name as String?) ?? "unnamed"

        let unsungBitmapKey = BitmapKey(
            appearanceName: appearance.name,
            scale: scale,
            colorSpaceName: colorSpaceName,
            isSung: false
        )
        let sungBitmapKey = BitmapKey(
            appearanceName: appearance.name,
            scale: scale,
            colorSpaceName: colorSpaceName,
            isSung: true
        )

        let needsSungBitmap = (sungWidth ?? 0) > 0
        let shouldUpdateUnsung = appliedUnsungBitmapKey != unsungBitmapKey || unsungImageLayer.contents == nil
        let shouldUpdateSung = needsSungBitmap && (appliedSungBitmapKey != sungBitmapKey || sungImageLayer.contents == nil)
        let shouldClearSung = !needsSungBitmap && sungImageLayer.contents != nil && appliedSungBitmapKey != sungBitmapKey

        guard shouldUpdateUnsung || shouldUpdateSung || shouldClearSung else { return }

        var unsungBitmap: CGImage?
        var sungBitmap: CGImage?
        if shouldUpdateUnsung || shouldUpdateSung {
            appearance.performAsCurrentDrawingAppearance {
                if shouldUpdateUnsung {
                    unsungBitmap = textBitmap(for: unsungBitmapKey, colorSpace: colorSpace)
                }
                if shouldUpdateSung {
                    sungBitmap = textBitmap(for: sungBitmapKey, colorSpace: colorSpace)
                }
            }
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if shouldUpdateUnsung {
            unsungImageLayer.contents = unsungBitmap
            unsungImageLayer.contentsScale = scale
            appliedUnsungBitmapKey = unsungBitmap != nil ? unsungBitmapKey : nil
        }
        if shouldUpdateSung {
            sungImageLayer.contents = sungBitmap
            sungImageLayer.contentsScale = scale
            appliedSungBitmapKey = sungBitmap != nil ? sungBitmapKey : nil
        } else if shouldClearSung {
            sungImageLayer.contents = nil
            appliedSungBitmapKey = nil
        }
        CATransaction.commit()
    }

    private func updateLayerGeometry() {
        ensureLayerHierarchy()
        let frame = textFrame
        let fullBounds = CGRect(origin: .zero, size: frame.size)
        let scale = currentBackingScaleFactor

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        textContainerLayer.contentsScale = scale
        textContainerLayer.position = frame.origin
        textContainerLayer.bounds = fullBounds

        sungClipLayer.contentsScale = scale
        unsungClipLayer.contentsScale = scale

        if let sungWidth, sungWidth > 0, sungImageLayer.contents != nil, frame.width > 0 {
            let clampedSungWidth = min(sungWidth, frame.width)
            sungClipLayer.isHidden = false
            sungClipLayer.position = .zero
            sungClipLayer.bounds = CGRect(x: 0, y: 0, width: clampedSungWidth, height: frame.height)
            sungImageLayer.position = .zero
            sungImageLayer.bounds = fullBounds

            let remainingUnsungWidth = max(0, frame.width - clampedSungWidth)
            unsungClipLayer.isHidden = remainingUnsungWidth <= 0
            unsungClipLayer.position = CGPoint(x: frame.width, y: 0)
            unsungClipLayer.bounds = CGRect(
                x: clampedSungWidth,
                y: 0,
                width: remainingUnsungWidth,
                height: frame.height
            )
            unsungImageLayer.position = .zero
            unsungImageLayer.bounds = fullBounds
        } else {
            sungClipLayer.isHidden = true
            unsungClipLayer.isHidden = frame.width <= 0 || frame.height <= 0
            unsungClipLayer.position = CGPoint(x: frame.width, y: 0)
            unsungClipLayer.bounds = fullBounds
            unsungImageLayer.position = .zero
            unsungImageLayer.bounds = fullBounds
        }
        CATransaction.commit()
    }

    /// Centred vertically on whole device pixels without upward bias (matching
    /// AppKit's `NSStatusBarButtonCell` 14 pt menu bar baseline instead of
    /// `MLMarqueeLabel`'s whole-point `.rounded(.up)` upward shift), centred
    /// horizontally when it fits, otherwise at the scroll position.
    package var textFrame: NSRect {
        let scale = currentBackingScaleFactor
        let originY = (((bounds.height - fieldSize.height) * 0.5) * scale).rounded(.down) / scale
        let originX = fieldSize.width <= bounds.width
            ? ((bounds.width - fieldSize.width) * 0.5).rounded()
            : scrollPosition
        return NSRect(x: originX, y: originY, width: fieldSize.width, height: fieldSize.height)
    }

    /// The cell `cellClass` gave this control, already set up the way
    /// MarqueeLabel set up its field.
    private var textCell: MenuBarMarqueeLabelCell? {
        cell as? MenuBarMarqueeLabelCell
    }

    private var currentBackingScaleFactor: CGFloat {
        window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
    }

    /// What `sizeToFit` gives the field: the cell size grown outward to whole
    /// device pixels. Half a point too narrow truncates the line; half a
    /// point too wide shows more of an overhanging glyph — a colour emoji at
    /// the end of a line — than MarqueeLabel's field, which clips at its
    /// frame.
    private func updateFieldSize() {
        guard let textCell, !stringValue.isEmpty else { return }
        fieldSize = backingAlignedRect(NSRect(origin: .zero, size: textCell.cellSize), options: .alignAllEdgesOutward).size
        cachedBitmaps.removeAll()
        appliedUnsungBitmapKey = nil
        appliedSungBitmapKey = nil
        updateCharacterBoundaries()
    }

    /// Lays the line out the way the cell draws it — its attributed string on
    /// one line, inset by the cell's text padding — and records where each
    /// character starts.
    ///
    /// The progress fills from the leading edge, so it only fits a line
    /// whose characters run left to right. A line with any right-to-left
    /// run gets no boundaries and shows no progress: filled from the left, a
    /// Hebrew line started out fully sung and emptied as it was sung. The
    /// runs' direction is what tells, not the order of the boundaries — a
    /// single Hebrew letter in an English line keeps them in order, its own
    /// width folded into the space before it.
    private func updateCharacterBoundaries() {
        guard let textCell, !stringValue.isEmpty else {
            characterBoundaries = []
            return
        }
        let attributedText = textCell.attributedStringValue
        let text = attributedText.string
        let line = CTLineCreateWithAttributedString(attributedText)
        let textOrigin = textCell.titleRect(forBounds: NSRect(origin: .zero, size: fieldSize)).minX
            + MenuBarMarqueeLabelCell.horizontalTextPadding
        let boundaries = (Array(text.indices) + [text.endIndex]).map { characterIndex in
            textOrigin + CTLineGetOffsetForStringIndex(line, characterIndex.utf16Offset(in: text), nil)
        }
        let glyphRuns = CTLineGetGlyphRuns(line) as? [CTRun] ?? []
        let runsLeftToRight = glyphRuns.allSatisfy { !CTRunGetStatus($0).contains(.rightToLeft) }
        characterBoundaries = runsLeftToRight ? boundaries : []
    }

    private func textBitmap(for key: BitmapKey, colorSpace: CGColorSpace) -> CGImage? {
        if cachedBitmaps[key] == nil {
            cachedBitmaps[key] = renderTextBitmap(scale: key.scale, colorSpace: colorSpace, textColor: key.isSung ? resolvedSungTextColor : nil)
        }
        return cachedBitmaps[key]
    }

    /// The line drawn by the cell — or, given `textColor`, by a copy of the
    /// cell in that colour, which leaves every other setting as it is.
    private func renderTextBitmap(scale: CGFloat, colorSpace: CGColorSpace, textColor: NSColor?) -> CGImage? {
        guard let textCell else { return nil }
        let drawingCell: NSTextFieldCell
        if let textColor, let recolouredCell = textCell.copy() as? NSTextFieldCell {
            recolouredCell.textColor = textColor
            drawingCell = recolouredCell
        } else {
            drawingCell = textCell
        }
        // Exactly the field's frame: in a running app the text field's layer
        // clips a glyph that overhangs it — a colour emoji at the end of a
        // line does — and so does this bitmap.
        let pixelWidth = Int((fieldSize.width * scale).rounded(.up))
        let pixelHeight = Int((fieldSize.height * scale).rounded(.up))
        guard pixelWidth > 0, pixelHeight > 0,
              let bitmapContext = CGContext(
                  data: nil,
                  width: pixelWidth,
                  height: pixelHeight,
                  bitsPerComponent: 8,
                  bytesPerRow: 0,
                  space: colorSpace,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            return nil
        }
        bitmapContext.scaleBy(x: scale, y: scale)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: bitmapContext, flipped: false)
        drawingCell.draw(withFrame: NSRect(origin: .zero, size: fieldSize), in: self)
        NSGraphicsContext.restoreGraphicsState()
        return bitmapContext.makeImage()
    }

    // MARK: - Scrolling

    private struct ScrollPlan {
        let travel: CGFloat
        let restDuration: TimeInterval
        let movingDuration: TimeInterval

        /// MarqueeLabel's split of the line's time: the moving part is the
        /// overflow's share of the text width, the rest is split evenly
        /// before and after.
        init(fieldWidth: CGFloat, visibleWidth: CGFloat, lineDisplayTime: TimeInterval) {
            self.travel = max(0, fieldWidth - visibleWidth)
            self.movingDuration = fieldWidth > 0 ? lineDisplayTime * Double(travel / fieldWidth) : 0
            self.restDuration = (lineDisplayTime - movingDuration) / 2
        }

        func position(at elapsed: TimeInterval) -> CGFloat {
            guard travel > 0, movingDuration > 0 else { return 0 }
            let progress = min(1, max(0, (elapsed - restDuration) / movingDuration))
            return -travel * CGFloat(progress)
        }

        func isMoving(at elapsed: TimeInterval) -> Bool {
            travel > 0 && elapsed >= restDuration && elapsed < restDuration + movingDuration
        }
    }

    private var scrollPlan: ScrollPlan {
        ScrollPlan(fieldWidth: fieldSize.width, visibleWidth: bounds.width, lineDisplayTime: lineDisplayTime)
    }

    // MARK: - Karaoke progress

    /// The lyrics time now, as the last anchor and the clock since tell it;
    /// stopped while paused.
    private var currentLyricsTime: TimeInterval {
        karaokeAnchorLyricsTime + ((pausedTime ?? clock()) - karaokeAnchorClockTime)
    }

    /// How far the sung part reaches at `lyricsTime`: nothing before the
    /// first character, the whole frame once the last one is sung, and in
    /// between the share of each character sung so far.
    private func sungWidth(atLyricsTime lyricsTime: TimeInterval) -> CGFloat? {
        guard let karaokeTiming, let lastBoundaryIndex = characterBoundaries.indices.last, lastBoundaryIndex > 0 else {
            return nil
        }
        let sungCharacterCount = min(max(0, karaokeTiming.sungCharacterCount(atLyricsTime: lyricsTime)), Double(lastBoundaryIndex))
        if sungCharacterCount <= 0 {
            return 0
        }
        if sungCharacterCount >= Double(lastBoundaryIndex) {
            // A glyph that overhangs the end of the line is sung too.
            return fieldSize.width
        }
        let characterIndex = Int(sungCharacterCount.rounded(.down))
        let characterShare = CGFloat(sungCharacterCount - Double(characterIndex))
        let characterStart = characterBoundaries[characterIndex]
        let characterEnd = characterBoundaries[characterIndex + 1]
        return snappedToDevicePixels(characterStart + (characterEnd - characterStart) * characterShare)
    }

    // MARK: - Motion

    /// Puts the line and its karaoke progress where the clock has them, and
    /// keeps them moving: the display link while either moves, otherwise a
    /// one-off timer for whichever starts moving first.
    private func updateMotion() {
        motionUpdateObserver?()
        stopMotionClocks()
        let plan = scrollPlan
        let elapsed = (pausedTime ?? clock()) - lineStartTime
        let lyricsTime = currentLyricsTime
        scrollPosition = snappedToDevicePixels(plan.position(at: elapsed))
        sungWidth = sungWidth(atLyricsTime: lyricsTime)

        guard pausedTime == nil, !isScreenAsleep, window != nil, !isHiddenOrHasHiddenAncestor else {
            return
        }
        var needsDisplayLink = plan.isMoving(at: elapsed)
        var secondsUntilMoving: TimeInterval?
        if plan.travel > 0, elapsed < plan.restDuration {
            secondsUntilMoving = plan.restDuration - elapsed
        }
        if let karaokeTiming, sungWidth != nil {
            let movingLyricsTimes = karaokeTiming.movingLyricsTimes
            if lyricsTime < movingLyricsTimes.lowerBound {
                secondsUntilMoving = min(secondsUntilMoving ?? .infinity, movingLyricsTimes.lowerBound - lyricsTime)
            } else if lyricsTime < movingLyricsTimes.upperBound {
                needsDisplayLink = true
            }
        }
        if needsDisplayLink {
            startDisplayLink()
        } else if let secondsUntilMoving {
            let timer = Timer(timeInterval: secondsUntilMoving, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.updateMotion() }
            }
            // Common modes, so the line keeps moving while a menu is open.
            RunLoop.main.add(timer, forMode: .common)
            restTimer = timer
        }
    }

    /// The screen's display link rather than the view's: the status item's
    /// window is not a real on-screen window on macOS 26 and later.
    private func startDisplayLink() {
        guard let screen = window?.screen ?? NSScreen.main ?? NSScreen.screens.first else { return }
        let displayLink = screen.displayLink(target: self, selector: #selector(displayLinkDidFire(_:)))
        let framesPerSecond = Float(maximumScrollFramesPerSecond > 0 ? maximumScrollFramesPerSecond : Self.defaultMaximumScrollFramesPerSecond)
        displayLink.preferredFrameRateRange = CAFrameRateRange(
            minimum: framesPerSecond,
            maximum: framesPerSecond,
            preferred: framesPerSecond
        )
        displayLink.add(to: .main, forMode: .common)
        self.displayLink = displayLink
    }

    private func stopMotionClocks() {
        restTimer?.invalidate()
        restTimer = nil
        displayLink?.invalidate()
        displayLink = nil
    }

    @objc private func displayLinkDidFire(_ displayLink: CADisplayLink) {
        advanceMotion()
    }

    package func advanceMotion() {
        let plan = scrollPlan
        let elapsed = clock() - lineStartTime
        let lyricsTime = currentLyricsTime
        scrollPosition = snappedToDevicePixels(plan.position(at: elapsed))
        sungWidth = sungWidth(atLyricsTime: lyricsTime)
        let karaokeIsMoving = karaokeTiming.map { sungWidth != nil && $0.movingLyricsTimes.contains(lyricsTime) } ?? false
        if !plan.isMoving(at: elapsed), !karaokeIsMoving {
            // Whatever moved has stopped: wait for the next thing to move, or
            // for nothing.
            updateMotion()
        }
    }

    /// Whole device pixels — half points on Retina, finer than the whole
    /// points MarqueeLabel's animated frame moves by.
    private func snappedToDevicePixels(_ position: CGFloat) -> CGFloat {
        let scale = currentBackingScaleFactor
        return (position * scale).rounded() / scale
    }

    // MARK: - Notifications

    private func startObservingNotifications() {
        guard notificationObservers.isEmpty else { return }
        let workspaceNotificationCenter = NSWorkspace.shared.notificationCenter
        notificationObservers = [
            (workspaceNotificationCenter, workspaceNotificationCenter.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.setScreenAsleep(true) }
            }),
            (workspaceNotificationCenter, workspaceNotificationCenter.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.setScreenAsleep(false) }
            }),
            // The accent colour is a system setting; the sung bitmaps were
            // drawn in the old one.
            (NotificationCenter.default, NotificationCenter.default.addObserver(forName: NSColor.systemColorsDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.systemColorsDidChange() }
            }),
        ]
    }

    private func stopObservingNotifications() {
        for (notificationCenter, observer) in notificationObservers {
            notificationCenter.removeObserver(observer)
        }
        notificationObservers = []
    }

    private func setScreenAsleep(_ isAsleep: Bool) {
        isScreenAsleep = isAsleep
        updateMotion()
    }

    private func systemColorsDidChange() {
        // A custom colour is not the accent colour, but it may be a system
        // colour that follows the same settings.
        discardSungBitmaps()
    }

    /// Drops the sung bitmaps, drawn in a colour that no longer applies.
    private func discardSungBitmaps() {
        cachedBitmaps = cachedBitmaps.filter { !$0.key.isSung }
        appliedSungBitmapKey = nil
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        sungImageLayer.contents = nil
        CATransaction.commit()
        if sungWidth != nil {
            updateLayerContents()
            updateLayerGeometry()
            needsDisplay = true
        }
    }
}
