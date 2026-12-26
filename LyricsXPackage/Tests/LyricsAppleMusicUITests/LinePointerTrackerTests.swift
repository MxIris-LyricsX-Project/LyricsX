import CoreGraphics
import Testing
@testable import LyricsAppleMusicUI

@MainActor
struct LinePointerTrackerTests {
    private final class Pointer {
        var location = CGPoint(x: 100, y: 200)
    }

    private let pointer = Pointer()

    private func makeTracker() -> AppleMusicLyrics.LinePointerTracker {
        AppleMusicLyrics.LinePointerTracker { [pointer] in pointer.location }
    }

    @Test func anyPointerCountsUntilTheRowsMove() {
        #expect(makeTracker().hasPointerMovedSinceRowsDid)
    }

    @Test func aPointerStillWhereTheRowsLeftItHasNotMoved() {
        let tracker = makeTracker()
        tracker.rowsDidMove()
        #expect(!tracker.hasPointerMovedSinceRowsDid)
        tracker.rowsDidMove()
        #expect(!tracker.hasPointerMovedSinceRowsDid)
    }

    /// However it got there: over a line, over the empty space above the first
    /// one, or while the button was down.
    @Test(arguments: [CGPoint(x: 101, y: 200), CGPoint(x: 100, y: 199), CGPoint(x: -40, y: 900)])
    func aPointerAnywhereElseHasMovedUntilTheRowsMoveAgain(location: CGPoint) {
        let tracker = makeTracker()
        tracker.rowsDidMove()
        pointer.location = location
        #expect(tracker.hasPointerMovedSinceRowsDid)
        tracker.rowsDidMove()
        #expect(!tracker.hasPointerMovedSinceRowsDid)
    }
}
