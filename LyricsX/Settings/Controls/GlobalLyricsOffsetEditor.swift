import LyricsXSettings
import SwiftUI
import UIFoundationSettingsUI

/// The global lyrics offset: a field of whole milliseconds, and the button
/// that opens the offsets kept per player and output device.
///
/// The field stores its text when editing ends, as the old field did: on
/// Return, and when it loses focus, goes away or the settings window closes.
/// The row's label is the layout's.
struct GlobalLyricsOffsetEditor: View {
    @State
    private var offsetField = GlobalLyricsOffsetField()

    @FocusState
    private var offsetFieldIsFocused: Bool

    @State
    private var isShowingPlaybackRouteLyricsOffsets = false

    var body: some View {
        HStack {
            TextField("Global offset (ms):", text: $offsetField.text)
                .labelsHidden()
                .multilineTextAlignment(.center)
                .frame(width: 100)
                .focused($offsetFieldIsFocused)
                .onSubmit { offsetField.store() }
            Button("Per Player & Output…") {
                isShowingPlaybackRouteLyricsOffsets = true
            }
        }
        .onAppear { offsetField.load() }
        .onChange(of: offsetFieldIsFocused) { _, isFocused in
            if !isFocused {
                offsetField.store()
            }
        }
        .onDisappear { offsetField.store() }
        .onSettingsWindowClose { offsetField.store() }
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
}
