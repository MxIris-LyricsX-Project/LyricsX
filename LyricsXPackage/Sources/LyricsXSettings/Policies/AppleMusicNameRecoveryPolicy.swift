import Foundation

/// Whether the app may use Apple Music through MusicKit, as
/// `MusicAuthorization.Status` says; the settings module does not import
/// MusicKit, so the app target converts it.
public enum AppleMusicAccess: Sendable {
    /// The user has not been asked yet.
    case notDetermined
    case denied
    /// Parental controls or a profile do not allow it.
    case restricted
    case authorized
}

/// What turning on name recovery came to.
public enum AppleMusicNameRecoveryOutcome: Equatable, Sendable {
    /// Access is granted: the setting is on.
    case enabled
    /// Access is denied or restricted: the switch goes back off, and the page
    /// tells the user where to grant access.
    case accessDenied

    /// What `Settings.LyricsSources.appleMusicNameRecoveryEnabled` becomes.
    public var isEnabled: Bool {
        self == .enabled
    }
}

/// The Apple Music page's name recovery switch
/// (`Settings.LyricsSources.appleMusicNameRecoveryEnabled`), which looks
/// tracks up in the Apple Music catalogue through MusicKit and so needs the
/// user's permission.
///
/// Turning it off needs nothing and stores `false` at once.
public enum AppleMusicNameRecoveryPolicy {
    /// Turns name recovery on if MusicKit allows it, asking the user through
    /// `requestAccess` only while they have not decided. A denial they made
    /// before is not asked about again: the system would not show its prompt
    /// a second time anyway.
    @MainActor
    public static func turnOn(
        currentAccess: AppleMusicAccess,
        requestAccess: @MainActor () async -> AppleMusicAccess
    ) async -> AppleMusicNameRecoveryOutcome {
        let access = switch currentAccess {
        case .notDetermined:
            await requestAccess()
        case .denied, .restricted, .authorized:
            currentAccess
        }
        return access == .authorized ? .enabled : .accessDenied
    }
}
