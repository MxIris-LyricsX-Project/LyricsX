import SwiftUI

extension View {
    /// Lays a classic pane's grid row out as the old window's `NSGridRow`
    /// with a fixed height: at least `height` tall, its content centred in
    /// it or at its top, as the row's `yPlacement` put it.
    ///
    /// Applied to a `GridRow`, it applies to each of the row's cells, so
    /// every cell is the row's height and places its content the same way,
    /// as `NSGridView` did with `rowAlignment` none. A cell taller than the
    /// old row — a caption that wraps to more lines in another language —
    /// makes the row taller rather than running into the next one.
    func classicGridRowHeight(_ height: CGFloat, yPlacement: VerticalAlignment = .center) -> some View {
        frame(minHeight: height, alignment: Alignment(horizontal: .leading, vertical: yPlacement))
    }
}
