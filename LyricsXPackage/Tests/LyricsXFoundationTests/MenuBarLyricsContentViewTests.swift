import AppKit
import Testing
@testable import LyricsXFoundation

struct MenuBarLyricsContentViewTests {
    @Test func requiredWidthMatchesLyricsAndControlsGeometry() {
        #expect(MenuBarLyricsContentView.requiredWidth(showsControls: false) == 183)
        #expect(MenuBarLyricsContentView.requiredWidth(showsControls: true) == 269)
        #expect(MenuBarLyricsContentView.requiredWidth(showsControls: true, controlButtonCount: 0) == 183)
    }

    @MainActor
    @Test func hidingControlsRemovesButtonsFromViewHierarchy() {
        let marqueeView = NSView(frame: .zero)
        let buttons = (0 ..< 3).map { _ in NSButton(frame: .zero) }
        let contentView = MenuBarLyricsContentView(
            marqueeLabel: marqueeView,
            controlButtons: buttons,
            showsControls: false
        )

        #expect(marqueeView.superview === contentView)
        #expect(buttons.allSatisfy { $0.superview == nil })
        #expect(contentView.subviews.count == 1)

        contentView.showsControls = true
        #expect(buttons.allSatisfy { $0.superview === contentView })
        #expect(contentView.subviews.count == 4)

        contentView.showsControls = false
        #expect(buttons.allSatisfy { $0.superview == nil })
        #expect(contentView.subviews.count == 1)
    }

    @MainActor
    @Test(arguments: [CGFloat(22), CGFloat(24), CGFloat(37)])
    func manualLayoutPositionsLyricsAndButtonsCenteredVertically(_ barHeight: CGFloat) {
        let marqueeView = NSView(frame: .zero)
        let buttons = (0 ..< 3).map { _ in NSButton(frame: .zero) }
        let contentView = MenuBarLyricsContentView(
            marqueeLabel: marqueeView,
            controlButtons: buttons,
            showsControls: true
        )
        contentView.frame = NSRect(
            x: 0,
            y: 0,
            width: MenuBarLyricsContentView.requiredWidth(showsControls: true),
            height: barHeight
        )
        contentView.layoutSubtreeIfNeeded()

        let expectedOriginY = ((barHeight - 24) * 0.5).rounded()
        #expect(marqueeView.frame == NSRect(x: 0, y: expectedOriginY, width: 183, height: 24))
        #expect(buttons[0].frame == NSRect(x: 189, y: expectedOriginY, width: 24, height: 24))
        #expect(buttons[1].frame == NSRect(x: 217, y: expectedOriginY, width: 24, height: 24))
        #expect(buttons[2].frame == NSRect(x: 245, y: expectedOriginY, width: 24, height: 24))
    }

    @MainActor
    @Test func hitTestPassesLyricsAndGapsThroughAndHitsMountedButtons() {
        let marqueeView = NSView(frame: .zero)
        let buttons = (0 ..< 3).map { _ in NSButton(frame: .zero) }
        let hostButton = NSView(frame: NSRect(x: 0, y: 0, width: 269, height: 22))
        let contentView = MenuBarLyricsContentView(
            marqueeLabel: marqueeView,
            controlButtons: buttons,
            showsControls: true
        )
        contentView.frame = hostButton.bounds
        hostButton.addSubview(contentView)
        contentView.layoutSubtreeIfNeeded()

        // Lyrics area and inter-element gaps pass through to the status bar button.
        #expect(contentView.hitTest(NSPoint(x: 90, y: 11)) == nil)
        #expect(contentView.hitTest(NSPoint(x: 186, y: 11)) == nil)
        #expect(contentView.hitTest(NSPoint(x: 215, y: 11)) == nil)

        // Mounted playback buttons receive clicks directly.
        #expect(contentView.hitTest(NSPoint(x: 200, y: 11)) === buttons[0])
        #expect(contentView.hitTest(NSPoint(x: 228, y: 11)) === buttons[1])
        #expect(contentView.hitTest(NSPoint(x: 256, y: 11)) === buttons[2])

        // Once controls are hidden, everything passes through.
        contentView.showsControls = false
        #expect(contentView.hitTest(NSPoint(x: 200, y: 11)) == nil)
    }

    @MainActor
    @Test func hitTestWorksInsideFlippedSuperviewLikeStatusBarButton() {
        final class FlippedHostView: NSView {
            override var isFlipped: Bool { true }
        }

        let marqueeView = NSView(frame: .zero)
        let buttons = (0 ..< 3).map { _ in NSButton(frame: .zero) }
        let flippedHostButton = FlippedHostView(frame: NSRect(x: 0, y: 0, width: 269, height: 22))
        let contentView = MenuBarLyricsContentView(
            marqueeLabel: marqueeView,
            controlButtons: buttons,
            showsControls: true
        )
        contentView.frame = flippedHostButton.bounds
        flippedHostButton.addSubview(contentView)
        contentView.layoutSubtreeIfNeeded()

        #expect(contentView.hitTest(NSPoint(x: 90, y: 11)) == nil)
        #expect(contentView.hitTest(NSPoint(x: 186, y: 11)) == nil)
        #expect(contentView.hitTest(NSPoint(x: 200, y: 11)) === buttons[0])
        #expect(contentView.hitTest(NSPoint(x: 228, y: 11)) === buttons[1])
        #expect(contentView.hitTest(NSPoint(x: 256, y: 11)) === buttons[2])
    }
}
