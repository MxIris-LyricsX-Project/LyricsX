import LyricsAppCore
import SwiftUI

/// A secure field for a lyrics source's token — Musixmatch's user token,
/// Apple Music's `media-user-token` — kept in the Keychain.
///
/// The field reads the token when it appears and stores it when editing ends,
/// as the old fields did: on Return, and when it loses focus, goes away or
/// the settings window closes. Storing a changed token rebuilds the lyrics
/// manager, which creates the sources with the tokens it reads. The label is
/// the layout's, as a `SecureField`'s.
struct LyricsSourceTokenTextField<Label: View>: View {
    @State
    private var tokenField: LyricsSourceTokenField

    @FocusState
    private var tokenFieldIsFocused: Bool

    private let prompt: Text

    private let label: Label

    init(token: LyricsSourceToken, prompt: Text, @ViewBuilder label: () -> Label) {
        _tokenField = State(initialValue: LyricsSourceTokenField(token: token))
        self.prompt = prompt
        self.label = label()
    }

    var body: some View {
        SecureField(text: $tokenField.text, prompt: prompt) {
            label
        }
        .focused($tokenFieldIsFocused)
        .onSubmit { tokenField.store() }
        .onAppear { tokenField.load() }
        .onChange(of: tokenFieldIsFocused) { _, isFocused in
            if !isFocused {
                tokenField.store()
            }
        }
        .onDisappear { tokenField.store() }
        .onSettingsWindowClose { tokenField.store() }
    }
}

/// A lyrics source token as its field edits it: the text in the field, read
/// from the Keychain when the field appears and stored there when editing
/// ends.
///
/// Storing a changed token rebuilds the lyrics manager, which creates the
/// sources with the tokens it reads.
@MainActor
@Observable
final class LyricsSourceTokenField {
    let token: LyricsSourceToken

    var text = ""

    /// What the Keychain holds, as far as this field knows; `nil` until
    /// `load()`.
    @ObservationIgnored
    private var storedText: String?

    init(token: LyricsSourceToken) {
        self.token = token
    }

    /// Reads the token into the field, once.
    func load() {
        guard storedText == nil else { return }
        let storedText = LyricsSourceTokenStore.token(token) ?? ""
        self.storedText = storedText
        text = storedText
    }

    /// Stores the text, trimmed, when it differs from what is stored; an empty
    /// field removes the token. Nothing before `load()`.
    func store() {
        guard let storedText else { return }
        let trimmedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmedText != storedText else { return }
        LyricsSourceTokenStore.store(trimmedText, for: token)
        self.storedText = trimmedText
        @Dependency(\.lyricsProviders) var lyricsProviders
        Task { @MainActor in await lyricsProviders.reloadProviders() }
    }
}
