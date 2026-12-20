import FoundationToolbox
import LyricsAppCore
import ServiceManagement

/// LyricsXHelper as a login item: registered while "Auto launch & quit with
/// music player" is on, so the helper runs at login and starts the app when
/// the preferred player launches.
///
/// `AppDelegate` calls it on each value of
/// `SettingsSnapshotReader.launchAndQuitWithPlayerChanges`, so the login item
/// follows the setting whatever turns it on or off.
@Loggable(subsystem: "com.JH.LyricsX.diagnostics", category: "HelperLoginItem")
enum HelperLoginItem {
    static func setRegistered(_ isRegistered: Bool) {
        let service = SMAppService.loginItem(identifier: lyricsXHelperIdentifier)
        do {
            if isRegistered {
                try service.register()
            } else {
                try service.unregister()
            }
        } catch {
            #log(.error, "Could not \(isRegistered ? "register" : "unregister", privacy: .public) the helper login item. (\(error, privacy: .public))")
        }
    }
}
