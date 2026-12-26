import CoreGraphics
import Testing
@testable import LyricsAppleMusicUI

@MainActor
struct LinePointerTrackerTests {
    private let tracker = AppleMusicLyrics.LinePointerTracker()

    @Test func theFirstLocationCountsAsAMove() {
        #expect(tracker.pointerMoved(to: CGPoint(x: 100, y: 200)))
    }

    /// AppKit reports `mouseEntered` for a line that scrolled under the pointer
    /// with the location the pointer already had.
    @Test func theSameLocationAgainIsAPointerAtRest() {
        _ = tracker.pointerMoved(to: CGPoint(x: 100, y: 200))
        #expect(!tracker.pointerMoved(to: CGPoint(x: 100, y: 200)))
        #expect(!tracker.pointerMoved(to: CGPoint(x: 100, y: 200)))
    }

    @Test(arguments: [CGPoint(x: 101, y: 200), CGPoint(x: 100, y: 199), CGPoint(x: -40, y: 900)])
    func aNewLocationIsAMove(location: CGPoint) {
        _ = tracker.pointerMoved(to: CGPoint(x: 100, y: 200))
        #expect(tracker.pointerMoved(to: location))
        #expect(!tracker.pointerMoved(to: location))
    }

    /// Converting to screen coordinates and back must not read as a move.
    @Test func aRoundingErrorIsNotAMove() {
        _ = tracker.pointerMoved(to: CGPoint(x: 100, y: 200))
        #expect(!tracker.pointerMoved(to: CGPoint(x: 100.0001, y: 199.9999)))
    }
}
