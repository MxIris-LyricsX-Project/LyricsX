import AppKit
import Combine
import LyricsXFoundation
import LyricsXSettings
import MusicKit
import SwiftUI
import UIFoundationSettingsUI

/// The Apple Music page: recovering original names through MusicKit, and the
/// `media-user-token` that turns on Apple Music lyrics, with the region and
/// lyrics language they are asked in.
///
/// It holds what the old Lab pane's "Apple Music" box held. Turning name
/// recovery on asks for access to Apple Music and goes back off when it is
/// denied (`AppleMusicNameRecoverySwitch`, one for every page made, so a page
/// opened again while access is asked for shows the request and then the
/// stored outcome); the row under the token says what
/// `AppController`'s token check found (`AppleMusicTokenStatus`). Both are
/// tested in the package. The token is stored in the Keychain through
/// `LyricsSourceTokenField`, as the Musixmatch token on the Lyrics Sources
/// page is; each stored change rebuilds the lyrics sources, which checks the
/// token again.
struct AppleMusicSettingsPage: View {
    static var settingsPage: SettingsPage {
        SettingsPage(
            String(localized: "Apple Music", comment: "Title of the settings page for Apple Music lyrics and name recovery."),
            id: SettingsPageIdentifier.appleMusic.rawValue,
            symbol: "music.note"
        ) {
            AppleMusicSettingsPage()
        }
    }

    private enum Field: Hashable {
        case token
        case storefront
        case lyricsLanguage
    }

    /// The name recovery switch, kept across the pages the window makes.
    private static let nameRecoverySwitch = AppleMusicNameRecoverySwitch(
        currentAccess: { AppleMusicAccess(MusicAuthorization.currentStatus) },
        requestAccess: { AppleMusicAccess(await MusicAuthorization.request()) },
        store: { isEnabled in
            @Dependency(\.settings) var settings
            settings.lyricsSources.appleMusicNameRecoveryEnabled = isEnabled
        },
        accessDenied: { AppleMusicSettingsPageModel.presentAccessDeniedAlert() }
    )

    @Setting(\.lyricsSources.appleMusicNameRecoveryEnabled)
    private var appleMusicNameRecoveryEnabled

    @State
    private var model = AppleMusicSettingsPageModel()

    @State
    private var token = LyricsSourceTokenField(token: .appleMusicMediaUser)

    @State
    private var storefront = AppleMusicOverrideField(\.appleMusicStorefront)

    @State
    private var lyricsLanguage = AppleMusicOverrideField(\.appleMusicLanguage)

    @FocusState
    private var focusedField: Field?

    var body: some View {
        SettingsForm {
            Section {
                Toggle(
                    "Recover original song and artist names via MusicKit (Apple Music only)",
                    isOn: Binding(
                        get: { Self.nameRecoverySwitch.isOn(stored: appleMusicNameRecoveryEnabled) },
                        set: { Self.nameRecoverySwitch.set($0) }
                    )
                )
            }

            Section {
                SecureField(
                    "User Token:",
                    text: $token.text,
                    prompt: Text("Paste media-user-token from music.apple.com")
                )
                .focused($focusedField, equals: .token)
                .onSubmit { store(.token) }
                AppleMusicTokenStatusView(status: model.tokenStatus, checkAgain: model.checkTokenAgain)
                TextField("Storefront:", text: $storefront.text, prompt: Text("Auto-detect (e.g. cn, us, jp)"))
                    .focused($focusedField, equals: .storefront)
                    .onSubmit { store(.storefront) }
                TextField("Lyrics Language:", text: $lyricsLanguage.text, prompt: Text("System default (e.g. zh-Hans, ja-JP)"))
                    .focused($focusedField, equals: .lyricsLanguage)
                    .onSubmit { store(.lyricsLanguage) }
            }
        }
        .onAppear {
            model.start()
            token.load()
            storefront.load()
            lyricsLanguage.load()
            // A token can expire while the app runs; what the row says should
            // be what Apple Music says now, not what it said at launch.
            model.checkTokenAgainIfOneIsStored()
        }
        // The page stays in the window while it is closed, so it does not
        // appear again when the window comes back; it checks then too, as the
        // old pane did on every appearance.
        .onSettingsWindowReopen(perform: model.checkTokenAgainIfOneIsStored)
        // The old fields stored their text when editing ended: on Return, and
        // when the field lost focus or the pane or its window went away.
        .onChange(of: focusedField) { previousField, _ in
            if let previousField {
                store(previousField)
            }
        }
        .onDisappear(perform: storePendingEdits)
        .onSettingsWindowClose(perform: storePendingEdits)
    }

    private func storePendingEdits() {
        store(.token)
        store(.storefront)
        store(.lyricsLanguage)
    }

    private func store(_ field: Field) {
        switch field {
        case .token:
            token.store()
        case .storefront:
            storefront.store()
        case .lyricsLanguage:
            lyricsLanguage.store()
        }
    }
}

/// What the Apple Music page keeps besides the settings model and its
/// fields: the token check's status.
@MainActor
@Observable
final class AppleMusicSettingsPageModel {
    /// What the token check found, once `start()` has run.
    private(set) var tokenStatus = AppleMusicTokenStatus.noToken

    @ObservationIgnored
    private var tokenCheckObservation: AnyCancellable?

    /// Follows `AppController`'s token check, once.
    func start() {
        guard tokenCheckObservation == nil else { return }
        tokenStatus = AppleMusicTokenStatus(AppController.shared.appleMusicTokenCheck)
        tokenCheckObservation = AppController.shared.$appleMusicTokenCheck
            .receive(on: DispatchQueue.main)
            .sink { [weak self] check in
                MainActor.assumeIsolated {
                    self?.tokenStatus = AppleMusicTokenStatus(check)
                }
            }
    }

    /// Asks Apple Music about the saved token again. `AppController` runs
    /// the check, so the Apple Music source follows the same verdict.
    func checkTokenAgain() {
        Task { @MainActor in await AppController.shared.updateLyricsManager() }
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

/// The region or lyrics language Apple Music lyrics are asked in, as the
/// Apple Music page edits it: blank for Apple Music's own choice.
///
/// Read when the page appears; stored when editing ends, trimmed. A changed
/// value rebuilds the lyrics sources, which check the token against it.
@MainActor
@Observable
final class AppleMusicOverrideField {
    var text = ""

    @ObservationIgnored
    private let keyPath: WritableKeyPath<LyricsXSettings.Settings.LyricsSources, String?>

    /// What the settings hold, as far as this field knows; `nil` until
    /// `load()`.
    @ObservationIgnored
    private var storedText: String?

    init(_ keyPath: WritableKeyPath<LyricsXSettings.Settings.LyricsSources, String?>) {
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
        Task { @MainActor in await AppController.shared.updateLyricsManager() }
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
