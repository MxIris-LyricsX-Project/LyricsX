import LyricsFoundation
import LyricsSettings
import SwiftUI
import UIFoundationSettingsUI

/// The global lyrics offset: a field of whole milliseconds, and the button
/// that opens the offsets kept per player and output device.
///
/// The field stores its text when editing ends, as the old field did: on
/// Return, and when it loses focus, goes away or the settings window closes.
/// In the sidebar style's grouped form (`.grouped`), it expands into two rows:
/// the global offset with a rounded-border field and a 100 ms stepper, then a
/// dedicated row for per-player and output offsets. In the classic style
/// (`.classic`), it stays a single row whose label is the grid's.
struct GlobalLyricsOffsetEditor: View {
    /// How the control is laid out; both looks edit the same global offset
    /// and open the same per-player and output offsets sheet.
    enum Style {
        /// Two grouped-form rows: the global offset field with a 100 ms
        /// stepper, and a second row for per-player and output offsets.
        case grouped
        /// One inline row for the classic grid: the offset field beside the
        /// "Per Player & Output…" button.
        case classic
    }

    private let style: Style

    @State
    private var offsetField = GlobalLyricsOffsetField()

    @FocusState
    private var offsetFieldIsFocused: Bool

    @State
    private var isShowingPlaybackRouteLyricsOffsets = false

    init(style: Style = .classic) {
        self.style = style
    }

    var body: some View {
        switch style {
        case .grouped:
            LabeledContent("Global offset (ms):") {
                HStack(spacing: 4) {
                    offsetTextField(width: 80, alignment: .trailing)
                        .textFieldStyle(.roundedBorder)
                        .monospacedDigit()
                    Stepper {
                        Text("Global offset (ms):")
                    } onIncrement: {
                        offsetField.step(direction: .increase)
                    } onDecrement: {
                        offsetField.step(direction: .decrease)
                    }
                    .labelsHidden()
                }
            }
            LabeledContent {
                routeOffsetsButton {
                    Text("Configure…")
                }
            } label: {
                Text("Per-player & output offsets")
                Text("Add extra offsets for specific players and audio outputs.")
            }
        case .classic:
            HStack {
                offsetTextField(width: 100, alignment: .center)
                routeOffsetsButton {
                    Text("Per Player & Output…")
                }
            }
        }
    }

    private func offsetTextField(width: CGFloat, alignment: TextAlignment) -> some View {
        TextField("Global offset (ms):", text: $offsetField.text)
            .labelsHidden()
            .multilineTextAlignment(alignment)
            .frame(width: width)
            .focused($offsetFieldIsFocused)
            .onSubmit { offsetField.store() }
            .onAppear { offsetField.load() }
            .onChange(of: offsetFieldIsFocused) { _, isFocused in
                if !isFocused {
                    offsetField.store()
                }
            }
            .onDisappear { offsetField.store() }
            .onSettingsWindowClose { offsetField.store() }
    }

    private func routeOffsetsButton<ButtonLabel: View>(@ViewBuilder label: () -> ButtonLabel) -> some View {
        Button(action: { isShowingPlaybackRouteLyricsOffsets = true }, label: label)
            .sheet(isPresented: $isShowingPlaybackRouteLyricsOffsets) {
                PlaybackRouteLyricsOffsetsSheet()
            }
    }
}

/// The global lyrics offset as its editor edits it: the text in the field,
/// stored when editing ends.
@MainActor
@Observable
final class GlobalLyricsOffsetField {
    var text = ""

    /// What the settings hold, as far as this field knows; `nil` until
    /// `load()`.
    @ObservationIgnored
    private var storedOffset: Int?

    /// Reads the stored offset into the field, once.
    func load() {
        guard storedOffset == nil else { return }
        @Dependency(\.settings) var settings
        let offset = settings.general.globalLyricsOffset
        storedOffset = offset
        text = String(offset)
    }

    /// Stores the text when it is a whole number of milliseconds that differs
    /// from what is stored. Any other text goes back to the stored offset,
    /// which is what the old field's number formatter kept.
    func store() {
        guard let storedOffset else { return }
        guard let offset = Int(text.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            text = String(storedOffset)
            return
        }
        text = String(offset)
        guard offset != storedOffset else { return }
        @Dependency(\.settings) var settings
        settings.general.globalLyricsOffset = offset
        self.storedOffset = offset
    }

    /// Steps the offset by one increment of `LyricsOffsetStepPolicy.step`
    /// (100 ms) from the edited value when it parses as an integer, or from
    /// the stored offset otherwise, and stores the result at once.
    func step(direction: LyricsOffsetStepPolicy.Direction) {
        guard let storedOffset else { return }
        let currentOffset = Int(text.trimmingCharacters(in: .whitespacesAndNewlines)) ?? storedOffset
        let nextOffset = LyricsOffsetStepPolicy.offset(steppedFrom: currentOffset, direction: direction)
        text = String(nextOffset)
        guard nextOffset != storedOffset else { return }
        @Dependency(\.settings) var settings
        settings.general.globalLyricsOffset = nextOffset
        self.storedOffset = nextOffset
    }
}
