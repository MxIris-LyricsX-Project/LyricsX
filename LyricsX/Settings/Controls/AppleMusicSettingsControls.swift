import AppKit
import Combine
import LyricsAppCore
import LyricsFoundation
import LyricsSettings
import MusicKit
import SwiftUI
import UIFoundationSettingsUI

/// The Apple Music settings both window styles lay out besides the token
/// field (`LyricsSourceTokenTextField`) and its status row
/// (`AppleMusicTokenStatusView`): recovering original names through MusicKit,
/// and the region and lyrics language Apple Music lyrics are asked in.
enum AppleMusicSettingsControls {
    /// The name recovery switch: one for every toggle made, so a request
    /// from a toggle that is gone still counts as the latest change.
    @MainActor
    static let nameRecoverySwitch = AppleMusicNameRecoverySwitch(
        currentAccess: { AppleMusicAccess(MusicAuthorization.currentStatus) },
        requestAccess: { AppleMusicAccess(await MusicAuthorization.request()) },
        store: { isEnabled in
            @Dependency(\.settings) var settings
            settings.lyricsSources.appleMusicNameRecoveryEnabled = isEnabled
        },
        accessDenied: { AppleMusicSettingsPageModel.presentAccessDeniedAlert() }
    )

    /// The switch that recovers original song and artist names through
    /// MusicKit.
    ///
    /// Turning it on asks for access to Apple Music and goes back off when it
    /// is denied (`AppleMusicNameRecoverySwitch`, tested in the package). One
    /// switch serves every toggle made, so a toggle made again while access is
    /// asked for shows the request and then the stored outcome. The label is
    /// the layout's, as a `Toggle`'s.
    struct NameRecoveryToggle<Label: View>: View {
        private static var nameRecoverySwitch: AppleMusicNameRecoverySwitch {
            AppleMusicSettingsControls.nameRecoverySwitch
        }

        @Setting(\.lyricsSources.appleMusicNameRecoveryEnabled)
        private var appleMusicNameRecoveryEnabled

        private let label: Label

        init(@ViewBuilder label: () -> Label) {
            self.label = label()
        }

        var body: some View {
            Toggle(
                isOn: Binding(
                    get: { Self.nameRecoverySwitch.isOn(stored: appleMusicNameRecoveryEnabled) },
                    set: { Self.nameRecoverySwitch.set($0) }
                )
            ) {
                label
            }
        }
    }

    /// A field for the region or the lyrics language Apple Music lyrics are
    /// asked in; blank leaves the choice to Apple Music.
    ///
    /// It reads the value when it appears and stores it when editing ends, as
    /// the old fields did: on Return, and when it loses focus, goes away or
    /// the settings window closes. A changed value rebuilds the lyrics
    /// sources, which check the token against it. The label is the layout's,
    /// as a `TextField`'s.
    struct OverrideTextField<Label: View>: View {
        @State
        private var overrideField: AppleMusicOverrideField

        @FocusState
        private var overrideFieldIsFocused: Bool

        private let prompt: Text

        private let label: Label

        init(
            _ keyPath: WritableKeyPath<LyricsSettings.Settings.LyricsSources, String?>,
            prompt: Text,
            @ViewBuilder label: () -> Label
        ) {
            _overrideField = State(initialValue: AppleMusicOverrideField(keyPath))
            self.prompt = prompt
            self.label = label()
        }

        var body: some View {
            TextField(text: $overrideField.text, prompt: prompt) {
                label
            }
            .focused($overrideFieldIsFocused)
            .onSubmit { overrideField.store() }
            .onAppear { overrideField.load() }
            .onChange(of: overrideFieldIsFocused) { _, isFocused in
                if !isFocused {
                    overrideField.store()
                }
            }
            .onDisappear { overrideField.store() }
            .onSettingsWindowClose { overrideField.store() }
        }
    }
}

/// What the Apple Music settings keep besides the settings model and their
/// fields: the token check's status, which `AppleMusicTokenStatusView` shows
/// under the token field.
///
/// The layout that shows the token keeps it, starts it and checks the token
/// again whenever it appears and whenever the window comes back.
@MainActor
@Observable
final class AppleMusicSettingsPageModel {
    /// What the token check found, once `start()` has run.
    private(set) var tokenStatus = AppleMusicTokenStatus.noToken

    @ObservationIgnored
    private var tokenCheckObservation: AnyCancellable?

    /// Follows `LyricsProviderCoordinator`'s token check, once.
    func start() {
        guard tokenCheckObservation == nil else { return }
        @Dependency(\.lyricsProviders) var lyricsProviders
        tokenStatus = AppleMusicTokenStatus(lyricsProviders.appleMusicTokenCheck)
        tokenCheckObservation = lyricsProviders.$appleMusicTokenCheck
            .receive(on: DispatchQueue.main)
            .sink { [weak self] check in
                MainActor.assumeIsolated {
                    self?.tokenStatus = AppleMusicTokenStatus(check)
                }
            }
    }

    /// Asks Apple Music about the saved token again. `LyricsProviderCoordinator`
    /// runs the check, so the Apple Music source follows the same verdict.
    func checkTokenAgain() {
        @Dependency(\.lyricsProviders) var lyricsProviders
        Task { @MainActor in await lyricsProviders.reloadProviders() }
    }

    func checkTokenAgainIfOneIsStored() {
        if LyricsSourceTokenStore.token(.appleMusicMediaUser) != nil {
            checkTokenAgain()
        }
    }

    static func presentAccessDeniedAlert() {
        let alert = NSAlert()
        alert.messageText = String(localized: "Apple Music access is required to recover original song and artist names.")
        alert.informativeText = String(localized: "Grant access in System Settings > Privacy & Security > Media & Apple Music, then try again.")
        alert.addButton(withTitle: String(localized: "OK"))
        alert.runModal()
    }
}

/// The region or lyrics language Apple Music lyrics are asked in, as its field
/// edits it: blank for Apple Music's own choice.
///
/// Read when the field appears; stored when editing ends, trimmed. A changed
/// value rebuilds the lyrics sources, which check the token against it.
@MainActor
@Observable
final class AppleMusicOverrideField {
    var text = ""

    @ObservationIgnored
    private let keyPath: WritableKeyPath<LyricsSettings.Settings.LyricsSources, String?>

    /// What the settings hold, as far as this field knows; `nil` until
    /// `load()`.
    @ObservationIgnored
    private var storedText: String?

    init(_ keyPath: WritableKeyPath<LyricsSettings.Settings.LyricsSources, String?>) {
        self.keyPath = keyPath
    }

    /// Reads the stored value into the field, once.
    func load() {
        guard storedText == nil else { return }
        @Dependency(\.settings) var settings
        let storedText = settings.lyricsSources[keyPath: keyPath] ?? ""
        self.storedText = storedText
        text = storedText
    }

    /// Nothing before `load()`.
    func store() {
        guard let storedText else { return }
        @Dependency(\.settings) var settings
        let trimmedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmedText != storedText else { return }
        settings.lyricsSources[keyPath: keyPath] = trimmedText.isEmpty ? nil : trimmedText
        self.storedText = trimmedText
        text = trimmedText
        @Dependency(\.lyricsProviders) var lyricsProviders
        Task { @MainActor in await lyricsProviders.reloadProviders() }
    }
}

private extension AppleMusicAccess {
    init(_ status: MusicAuthorization.Status) {
        switch status {
        case .notDetermined:
            self = .notDetermined
        case .denied:
            self = .denied
        case .restricted:
            self = .restricted
        case .authorized:
            self = .authorized
        @unknown default:
            self = .denied
        }
    }
}
