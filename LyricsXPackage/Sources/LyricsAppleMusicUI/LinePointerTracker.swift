import CoreGraphics

extension AppleMusicLyrics {
    /// Tells a pointer that moves onto a line from a line that scrolls under a
    /// pointer at rest. AppKit reports both as `mouseEntered(with:)`, the second
    /// with the location the pointer already had.
    ///
    /// Every line change moves the rows, so without this a pointer left on the
    /// lyrics — in full screen there is little else to leave it on — lit one
    /// line after another as they passed. The container hands all its rows the
    /// same tracker, because the pointer rests while the rows under it change.
    @MainActor
    final class LinePointerTracker {
        /// Below this the location is the same one, converted to another
        /// coordinate system and back.
        private static let restingTolerance: CGFloat = 0.01

        private var lastLocation: CGPoint?

        /// Records where the pointer is, in screen coordinates, and returns
        /// whether that is somewhere else than last time. The first location
        /// counts as a move.
        @discardableResult
        func pointerMoved(to location: CGPoint) -> Bool {
            defer { lastLocation = location }
            guard let lastLocation else { return true }
            return abs(location.x - lastLocation.x) > Self.restingTolerance
                || abs(location.y - lastLocation.y) > Self.restingTolerance
        }
    }
}
