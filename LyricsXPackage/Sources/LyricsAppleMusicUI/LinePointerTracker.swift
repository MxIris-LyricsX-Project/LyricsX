import AppKit

extension AppleMusicLyrics {
    /// Tells a pointer that moves onto a line from a line that scrolls under a
    /// pointer at rest. AppKit reports both as `mouseEntered(with:)`.
    ///
    /// Every line change moves the rows, so without this a pointer left on the
    /// lyrics — in full screen there is little else to leave it on — lit one
    /// line after another as they passed. The container notes where the pointer
    /// is whenever its rows move, and a line is only pointed at once the pointer
    /// is somewhere else. Remembering the rows' moves rather than the pointer's
    /// is what makes it hold wherever the pointer came to rest: over the empty
    /// space above the first line and over the interlude dots there is no row to
    /// see it move.
    @MainActor
    final class LinePointerTracker {
        /// Where the pointer is now.
        let pointerLocation: () -> CGPoint
        private var locationWhenRowsMoved: CGPoint?

        /// `pointerLocation` is in any one coordinate system that stays put while
        /// the rows move; screen coordinates by default.
        init(pointerLocation: @escaping () -> CGPoint = { NSEvent.mouseLocation }) {
            self.pointerLocation = pointerLocation
        }

        func rowsDidMove() {
            locationWhenRowsMoved = pointerLocation()
        }

        /// Whether the pointer is somewhere else than when the rows last moved.
        /// True while they have not moved at all.
        var hasPointerMovedSinceRowsDid: Bool {
            guard let locationWhenRowsMoved else { return true }
            return pointerLocation() != locationWhenRowsMoved
        }
    }
}
