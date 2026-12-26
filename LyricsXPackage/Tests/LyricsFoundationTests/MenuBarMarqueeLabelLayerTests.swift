import AppKit
import LyricsCore
import QuartzCore
import Testing
import LyricsPolicies
@testable import LyricsUI

@Suite(.serialized)
struct MenuBarMarqueeLabelLayerTests {
    private static let shortLine = "Let It Go, let it go"
    private static let longLine = "终于做了这个决定，别人怎么说我不理，要随着我的心，大步踏出去"

    private static func makeKaraokeTiming(for text: String, lineStart: TimeInterval = 10) -> KaraokeLineTiming {
        let tags = (0 ..< text.count).map { index in
            LyricsLine.Attachments.InlineTimeTag.Tag(index: index, time: Double(index) * 0.2)
        }
        let timeTag = LyricsLine.Attachments.InlineTimeTag(tags: tags, duration: Double(text.count) * 0.2)
        guard let timing = KaraokeLineTiming(lineStart: lineStart, characterCount: text.count, timeTag: timeTag) else {
            preconditionFailure("Expected valid karaoke timing for \(text)")
        }
        return timing
    }

    @available(macOS 26, *)
    @MainActor
    private static func sublayers(of label: MenuBarMarqueeLabel) throws -> (
        textContainer: CALayer,
        sungClip: CALayer,
        sungImage: CALayer,
        unsungClip: CALayer,
        unsungImage: CALayer
    ) {
        let textContainer = try #require(label.layer?.sublayers?.first)
        let clipLayers = try #require(textContainer.sublayers)
        try #require(clipLayers.count == 2)
        let sungClip = clipLayers[0]
        let unsungClip = clipLayers[1]
        let sungImage = try #require(sungClip.sublayers?.first)
        let unsungImage = try #require(unsungClip.sublayers?.first)
        return (textContainer, sungClip, sungImage, unsungClip, unsungImage)
    }

    @MainActor
    @Test func usesUpdateLayerWithoutIntrinsicContentSize() throws {
        guard #available(macOS 26, *) else { return }
        let label = MenuBarMarqueeLabel(frame: NSRect(x: 0, y: 0, width: 183, height: 24))
        #expect(label.wantsLayer)
        #expect(label.wantsUpdateLayer)
        #expect(label.clipsToBounds)
        #expect(label.intrinsicContentSize == NSSize(width: NSView.noIntrinsicMetric, height: NSView.noIntrinsicMetric))
    }

    @MainActor
    @Test func textFrameVerticallyCentersOnDevicePixelsWithoutUpwardBias() throws {
        guard #available(macOS 26, *) else { return }
        let label = MenuBarMarqueeLabel(frame: NSRect(x: 0, y: 0, width: 183, height: 24))
        label.setStringValue("是否还会有感觉", lineDisplayTime: 10)

        let scale = NSScreen.main?.backingScaleFactor ?? 2
        let expectedOriginY = (((24 - label.fieldSize.height) * 0.5) * scale).rounded(.down) / scale
        #expect(label.textFrame.origin.y == expectedOriginY)
        let layers = try Self.sublayers(of: label)
        #expect(layers.textContainer.position.y == expectedOriginY)
    }

    @MainActor
    @Test func advancingScrollPositionDoesNotInvalidateViewDisplay() throws {
        guard #available(macOS 26, *) else { return }
        var currentTime: CFTimeInterval = 0
        let label = MenuBarMarqueeLabel(frame: NSRect(x: 0, y: 0, width: 183, height: 24))
        label.clock = { currentTime }
        label.setStringValue(Self.longLine, lineDisplayTime: 10)

        var invalidationCount = 0
        var drawCount = 0
        label.displayInvalidationObserver = { invalidationCount += 1 }
        label.drawingObserver = { drawCount += 1 }

        // Simulate display-link ticks through the moving phase.
        currentTime = 4.5
        label.advanceMotion()
        let firstPosition = label.scrollPosition
        currentTime = 5.5
        label.advanceMotion()
        let secondPosition = label.scrollPosition

        #expect(firstPosition < 0, "expected the long line to have scrolled")
        #expect(secondPosition < firstPosition, "expected scrollPosition to keep advancing")
        #expect(invalidationCount == 0, "advancing scrollPosition must not call needsDisplay and trigger replicant snapshots")
        #expect(drawCount == 0)

        let layers = try Self.sublayers(of: label)
        #expect(layers.textContainer.position.x == secondPosition)
    }

    @MainActor
    @Test func advancingKaraokeProgressDoesNotInvalidateViewDisplay() throws {
        guard #available(macOS 26, *) else { return }
        var currentTime: CFTimeInterval = 0
        let label = MenuBarMarqueeLabel(frame: NSRect(x: 0, y: 0, width: 183, height: 24))
        label.clock = { currentTime }
        label.setStringValue(Self.shortLine, lineDisplayTime: 10)
        let timing = Self.makeKaraokeTiming(for: Self.shortLine, lineStart: 10)
        label.setKaraokeTiming(timing, lyricsTime: 10)

        var invalidationCount = 0
        var drawCount = 0
        label.displayInvalidationObserver = { invalidationCount += 1 }
        label.drawingObserver = { drawCount += 1 }

        // Simulate display-link ticks across the sung line.
        currentTime = 1.0
        label.advanceMotion()
        let firstSungWidth = try #require(label.sungWidth)
        currentTime = 2.0
        label.advanceMotion()
        let secondSungWidth = try #require(label.sungWidth)

        #expect(firstSungWidth > 0, "expected karaoke progress to advance")
        #expect(secondSungWidth > firstSungWidth, "expected sungWidth to keep growing")
        #expect(invalidationCount == 0, "advancing sungWidth must not call needsDisplay and trigger replicant snapshots")
        #expect(drawCount == 0)

        let layers = try Self.sublayers(of: label)
        #expect(!layers.sungClip.isHidden)
        #expect(layers.sungClip.bounds.width == secondSungWidth)
    }

    @MainActor
    @Test func effectiveAppearanceChangeReRendersSublayersWithoutExtraDisplayInvalidation() throws {
        guard #available(macOS 26, *) else { return }
        final class BaselineLayerControl: NSControl {
            override var wantsUpdateLayer: Bool { true }
            var invalidationCount = 0
            private var isReporting = false

            override var needsDisplay: Bool {
                get { super.needsDisplay }
                set {
                    if newValue, !isReporting {
                        isReporting = true
                        defer { isReporting = false }
                        invalidationCount += 1
                        super.needsDisplay = newValue
                        return
                    }
                    super.needsDisplay = newValue
                }
            }

            override func setNeedsDisplay(_ invalidRect: NSRect) {
                if !invalidRect.isEmpty, !isReporting {
                    isReporting = true
                    defer { isReporting = false }
                    invalidationCount += 1
                    super.setNeedsDisplay(invalidRect)
                    return
                }
                super.setNeedsDisplay(invalidRect)
            }
        }

        let aquaAppearance = try #require(NSAppearance(named: .aqua))
        let darkAquaAppearance = try #require(NSAppearance(named: .darkAqua))

        let container = NSView(frame: NSRect(x: 0, y: 0, width: 183, height: 24))
        container.appearance = aquaAppearance

        let baselineControl = BaselineLayerControl(frame: container.bounds)
        baselineControl.wantsLayer = true
        baselineControl.layerContentsRedrawPolicy = .onSetNeedsDisplay
        container.addSubview(baselineControl)

        let label = MenuBarMarqueeLabel(frame: container.bounds)
        container.addSubview(label)
        label.sungTextColor = .labelColor
        label.setStringValue(Self.shortLine, lineDisplayTime: 10)
        let timing = Self.makeKaraokeTiming(for: Self.shortLine, lineStart: 10)
        label.setKaraokeTiming(timing, lyricsTime: 11.5)

        let layers = try Self.sublayers(of: label)
        let aquaUnsungBitmap = try #require(layers.unsungImage.contents) as AnyObject
        let aquaSungBitmap = try #require(layers.sungImage.contents) as AnyObject

        var labelInvalidationCount = 0
        baselineControl.invalidationCount = 0
        label.displayInvalidationObserver = { labelInvalidationCount += 1 }

        // Propagate appearance from the superview, just like NSStatusBarWindow does
        // during replicant capture.
        container.appearance = darkAquaAppearance

        let darkUnsungBitmap = try #require(layers.unsungImage.contents) as AnyObject
        let darkSungBitmap = try #require(layers.sungImage.contents) as AnyObject

        #expect(darkUnsungBitmap !== aquaUnsungBitmap, "unsung bitmap must refresh for the new effectiveAppearance")
        #expect(darkSungBitmap !== aquaSungBitmap, "sung bitmap must refresh for the new effectiveAppearance")
        #expect(
            labelInvalidationCount == baselineControl.invalidationCount,
            "viewDidChangeEffectiveAppearance() must not add display invalidations beyond stock NSControl"
        )

        // Calling viewDidChangeEffectiveAppearance() directly after propagation must also add zero invalidations.
        labelInvalidationCount = 0
        label.viewDidChangeEffectiveAppearance()
        #expect(labelInvalidationCount == 0)
    }

    @MainActor
    @Test func reenteringKaraokeProgressAfterAppearanceChangeRefreshesSungBitmap() throws {
        guard #available(macOS 26, *) else { return }
        let aquaAppearance = try #require(NSAppearance(named: .aqua))
        let darkAquaAppearance = try #require(NSAppearance(named: .darkAqua))

        var currentTime: CFTimeInterval = 0
        let label = MenuBarMarqueeLabel(frame: NSRect(x: 0, y: 0, width: 183, height: 24))
        label.clock = { currentTime }
        label.appearance = aquaAppearance
        label.sungTextColor = .labelColor
        label.setStringValue(Self.shortLine, lineDisplayTime: 10)
        let timing = Self.makeKaraokeTiming(for: Self.shortLine, lineStart: 10)

        // Advance into sung state under Aqua so sungImageLayer caches the Aqua bitmap.
        label.setKaraokeTiming(timing, lyricsTime: 11.5)
        let layers = try Self.sublayers(of: label)
        let aquaSungBitmap = try #require(layers.sungImage.contents) as AnyObject

        // Clear progress (e.g. toggle karaoke off or seek before first syllable),
        // then switch appearance while sungWidth is nil/0.
        label.setKaraokeTiming(nil, lyricsTime: 11.5)
        label.appearance = darkAquaAppearance
        label.viewDidChangeEffectiveAppearance()

        // Re-enter sung state under DarkAqua: sungImageLayer must NOT show stale Aqua bitmap.
        currentTime = 1
        label.setKaraokeTiming(timing, lyricsTime: 11.5)
        let darkSungBitmap = try #require(layers.sungImage.contents) as AnyObject
        #expect(darkSungBitmap !== aquaSungBitmap, "sung bitmap must match DarkAqua rather than keeping stale Aqua contents")
    }

    @MainActor
    @Test func updateLayerUsesEffectiveAppearanceRatherThanThreadDrawingAppearance() throws {
        guard #available(macOS 26, *) else { return }
        let aquaAppearance = try #require(NSAppearance(named: .aqua))
        let vibrantDarkAppearance = try #require(NSAppearance(named: .vibrantDark))

        let label = MenuBarMarqueeLabel(frame: NSRect(x: 0, y: 0, width: 183, height: 24))
        label.appearance = vibrantDarkAppearance
        label.setStringValue(Self.shortLine, lineDisplayTime: 10)

        let layers = try Self.sublayers(of: label)
        let vibrantDarkUnsungBitmap = try #require(layers.unsungImage.contents) as AnyObject

        // Invoke updateLayer() while thread-local currentDrawing() is a different appearance.
        aquaAppearance.performAsCurrentDrawingAppearance {
            label.updateLayer()
        }

        let bitmapAfterUpdateLayer = try #require(layers.unsungImage.contents) as AnyObject
        #expect(
            bitmapAfterUpdateLayer === vibrantDarkUnsungBitmap,
            "updateLayer() must resolve bitmaps against effectiveAppearance, not stale thread currentDrawing()"
        )
    }

    @MainActor
    @Test func lowFrequencyChangesInvalidateViewOnceForInactiveDisplayReplicants() throws {
        guard #available(macOS 26, *) else { return }
        var currentTime: CFTimeInterval = 0
        let label = MenuBarMarqueeLabel(frame: NSRect(x: 0, y: 0, width: 183, height: 24))
        label.clock = { currentTime }

        var invalidationCount = 0
        label.displayInvalidationObserver = { invalidationCount += 1 }

        // Setting a new line dirties the view so inactive displays refresh.
        label.setStringValue(Self.shortLine, lineDisplayTime: 10)
        #expect(invalidationCount > 0)

        invalidationCount = 0
        label.setStringValue("Another lyric line", lineDisplayTime: 10)
        #expect(invalidationCount > 0)

        // Changing sung color while karaoke progress is active dirties exactly once.
        let timing = Self.makeKaraokeTiming(for: "Another lyric line", lineStart: 10)
        label.setKaraokeTiming(timing, lyricsTime: 11.5)
        invalidationCount = 0
        label.sungTextColor = NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)
        #expect(invalidationCount == 1)

        // Switching to a different karaoke timing for repeated identical text dirties once.
        let repeatedTiming = Self.makeKaraokeTiming(for: "Another lyric line", lineStart: 40)
        invalidationCount = 0
        label.setKaraokeTiming(repeatedTiming, lyricsTime: 40.5)
        #expect(invalidationCount == 1)

        // Pausing mid-progress dirties exactly once; calling pause again while paused does not.
        invalidationCount = 0
        currentTime = 1
        label.setPlaybackPaused(true)
        #expect(invalidationCount == 1)

        invalidationCount = 0
        label.setPlaybackPaused(true)
        #expect(invalidationCount == 0)

        // Disabling karaoke progress dirties exactly once so inactive displays clear highlight.
        invalidationCount = 0
        label.setKaraokeTiming(nil, lyricsTime: 12.5)
        #expect(invalidationCount == 1)

        // Resizing dirties exactly once.
        invalidationCount = 0
        label.setFrameSize(NSSize(width: 200, height: 24))
        #expect(invalidationCount == 1)
    }
}
