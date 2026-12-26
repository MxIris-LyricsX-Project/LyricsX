import Foundation
import Observation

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

/// The Apple Music page's name recovery switch while the page is open, and
/// after: what it shows, and the access requests turning it on starts.
///
/// The switch shows the stored setting, except while access is being asked
/// for, when it shows what the user turned it to. The app keeps one for every
/// page it makes, so a page left and opened again while MusicKit has not
/// answered shows the request still going, then the stored outcome; and the
/// last change the user made wins, whichever page it was made on.
@MainActor
@Observable
public final class AppleMusicNameRecoverySwitch {
    /// What the user turned the switch to while access is asked for; `nil`
    /// when nothing is pending, and the switch shows the stored setting.
    public private(set) var pendingValue: Bool?

    /// The access request the latest change started, for tests to wait on.
    @ObservationIgnored
    public private(set) var accessRequest: Task<Void, Never>?

    /// Counts the changes, so an answer to an access request that comes back
    /// after the user changed the switch again is dropped.
    @ObservationIgnored
    private var changeCount = 0

    @ObservationIgnored
    private let currentAccess: @MainActor () -> AppleMusicAccess

    @ObservationIgnored
    private let requestAccess: @MainActor () async -> AppleMusicAccess

    @ObservationIgnored
    private let store: @MainActor (Bool) -> Void

    @ObservationIgnored
    private let accessDenied: @MainActor () -> Void

    /// - Parameters:
    ///   - currentAccess: MusicKit's answer so far, read when the switch is
    ///     turned on.
    ///   - requestAccess: asks the user, while they have not decided.
    ///   - store: writes `Settings.LyricsSources.appleMusicNameRecoveryEnabled`.
    ///   - accessDenied: tells the user where to grant access.
    public init(
        currentAccess: @escaping @MainActor () -> AppleMusicAccess,
        requestAccess: @escaping @MainActor () async -> AppleMusicAccess,
        store: @escaping @MainActor (Bool) -> Void,
        accessDenied: @escaping @MainActor () -> Void
    ) {
        self.currentAccess = currentAccess
        self.requestAccess = requestAccess
        self.store = store
        self.accessDenied = accessDenied
    }

    /// What the switch shows, given what the settings hold now.
    public func isOn(stored: Bool) -> Bool {
        pendingValue ?? stored
    }

    /// Turning the switch off stores it at once. Turning it on shows it on
    /// and stores it only once MusicKit allows access
    /// (`AppleMusicNameRecoveryPolicy`); when access is denied the switch
    /// goes back off and `accessDenied` runs.
    public func set(_ isOn: Bool) {
        changeCount += 1
        guard isOn else {
            pendingValue = nil
            accessRequest = nil
            store(false)
            return
        }
        pendingValue = true
        let changeCount = changeCount
        accessRequest = Task { @MainActor [weak self] in
            guard let self else { return }
            let outcome = await AppleMusicNameRecoveryPolicy.turnOn(
                currentAccess: currentAccess(),
                requestAccess: requestAccess
            )
            guard changeCount == self.changeCount else { return }
            pendingValue = nil
            store(outcome.isEnabled)
            if outcome == .accessDenied {
                accessDenied()
            }
        }
    }
}
