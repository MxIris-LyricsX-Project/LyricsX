import Foundation
import Testing
import UIFoundationSettings
@testable import LyricsXSettings

// What a control shows after it writes through the binding proxy. With
// NSUserDefaultsController, clearing a field removed the key, so the control
// came back showing the registered default; and every write posted KVO for
// the key, so a control always re-read the stored value. The proxy has to do
// the same, or a cleared or refused field keeps showing what was never stored.

/// Counts the KVO notifications one key of the proxy posts.
private final class KeyChangeCounter: NSObject {
    private(set) var notificationCount = 0

    override func observeValue(forKeyPath keyPath: String?, of object: Any?, change: [NSKeyValueChangeKey: Any]?, context: UnsafeMutableRawPointer?) {
        notificationCount += 1
    }
}

@MainActor
private func makeSettings() -> SettingsAccess {
    SettingsAccess(store: SettingsStore(defaultValue: Settings(), storage: InMemorySettingsStorage(), autoSaveDelay: .seconds(60)))
}

@MainActor
private func countingNotifications(for key: String, of settings: SettingsAccess, during write: () -> Void) -> Int {
    let counter = KeyChangeCounter()
    settings.bindingValues.addObserver(counter, forKeyPath: key, options: [], context: nil)
    write()
    settings.bindingValues.removeObserver(counter, forKeyPath: key)
    return counter.notificationCount
}

@Test @MainActor
func aClearedFieldGoesBackToItsDefault() {
    let settings = makeSettings()
    settings.general.globalLyricsOffset = 300

    let notificationCount = countingNotifications(for: "GlobalLyricsOffset", of: settings) {
        settings.bindingValues.setValue(nil, forKey: "GlobalLyricsOffset")
    }

    #expect(settings.general.globalLyricsOffset == Settings.General.default.globalLyricsOffset)
    #expect((settings.bindingValues.value(forKey: "GlobalLyricsOffset") as? NSNumber)?.intValue == 0)
    #expect(notificationCount >= 1)
}

@Test @MainActor
func aClearedFieldAlreadyAtItsDefaultStillShowsTheDefault() {
    let settings = makeSettings()
    settings.general.globalLyricsOffset = Settings.General.default.globalLyricsOffset

    let notificationCount = countingNotifications(for: "GlobalLyricsOffset", of: settings) {
        settings.bindingValues.setValue(nil, forKey: "GlobalLyricsOffset")
    }

    // Nothing changed in the model, but the control showing an empty field
    // has to be told to read the value again.
    #expect(notificationCount == 1)
}

@Test @MainActor
func aRefusedWriteTellsTheControlToReadTheModelAgain() {
    let settings = makeSettings()
    settings.general.globalLyricsOffset = 300

    let notificationCount = countingNotifications(for: "GlobalLyricsOffset", of: settings) {
        settings.bindingValues.setValue("not a number", forKey: "GlobalLyricsOffset")
    }

    #expect(settings.general.globalLyricsOffset == 300)
    #expect(notificationCount == 1)
}

@Test @MainActor
func aWriteThatChangesTheModelNotifiesOnce() {
    let settings = makeSettings()
    settings.general.globalLyricsOffset = 300

    let notificationCount = countingNotifications(for: "GlobalLyricsOffset", of: settings) {
        settings.bindingValues.setValue(NSNumber(value: 500), forKey: "GlobalLyricsOffset")
    }

    #expect(settings.general.globalLyricsOffset == 500)
    #expect(notificationCount == 1)
}

@Test
func aProcessWithoutABundleIdentifierKeepsOutOfTheAppsDirectories() {
    let directoryName = Settings.applicationDirectoryName(bundleIdentifier: nil)
    #expect(directoryName != "com.JH.LyricsX")
    #expect(directoryName != "dev.JH.LyricsX")
    #expect(Settings.applicationDirectoryName(bundleIdentifier: "dev.JH.LyricsX") == "dev.JH.LyricsX")
}
