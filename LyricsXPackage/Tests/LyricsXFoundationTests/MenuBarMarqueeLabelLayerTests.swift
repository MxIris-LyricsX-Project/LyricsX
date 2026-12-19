import AppKit
import LyricsCore
import QuartzCore
import Testing
@testable import LyricsXFoundation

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

        let textContainerLayer = try #require(label.layer?.sublayers?.first)
        #expect(textContainerLayer.position.x == secondPosition)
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

        let textContainerLayer = try #require(label.layer?.sublayers?.first)
        let sungClipLayer = try #require(textContainerLayer.sublayers?.first)
        #expect(!sungClipLayer.isHidden)
        #expect(sungClipLayer.bounds.width == secondSungWidth)
    }

    @MainActor
    @Test func effectiveAppearanceChangeDoesNotInvalidateViewDisplay() throws {
        guard #available(macOS 26, *) else { return }
        let label = MenuBarMarqueeLabel(frame: NSRect(x: 0, y: 0, width: 183, height: 24))
        label.setStringValue(Self.shortLine, lineDisplayTime: 10)

        var invalidationCount = 0
        label.displayInvalidationObserver = { invalidationCount += 1 }

        label.viewDidChangeEffectiveAppearance()

        #expect(invalidationCount == 0, "appearance flips during replicant capture must never re-dirty the view")
    }

    @MainActor
    @Test func lowFrequencyChangesInvalidateViewForInactiveDisplayReplicants() throws {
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

        // Changing sung color while karaoke progress is active dirties the view.
        let timing = Self.makeKaraokeTiming(for: "Another lyric line", lineStart: 10)
        label.setKaraokeTiming(timing, lyricsTime: 11.5)
        invalidationCount = 0
        label.sungTextColor = NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)
        #expect(invalidationCount > 0)

        // Pausing mid-progress dirties once; calling pause again while paused does not.
        invalidationCount = 0
        currentTime = 1
        label.setPlaybackPaused(true)
        #expect(invalidationCount > 0)

        invalidationCount = 0
        label.setPlaybackPaused(true)
        #expect(invalidationCount == 0)

        // Disabling karaoke progress dirties once so inactive displays clear highlight.
        invalidationCount = 0
        label.setKaraokeTiming(nil, lyricsTime: 12.5)
        #expect(invalidationCount > 0)

        // Resizing dirties once.
        invalidationCount = 0
        label.setFrameSize(NSSize(width: 200, height: 24))
        #expect(invalidationCount > 0)
    }
}
