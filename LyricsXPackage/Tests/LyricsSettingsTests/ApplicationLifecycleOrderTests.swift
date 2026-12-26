import Foundation
import Testing

// AppDelegate lives in the app target, which has no tests, so these read its
// source. Runtime configuration runs first; settings have to be loaded —
// migrated, the first time — after both UserDefaults migrations and the
// defaults registration they rely on, and before `LyricsPlaybackCoordinator`,
// the first code to read a setting; and quitting has to write what the
// auto-save delay still holds.

private func appDelegateSource() throws -> String {
    try ApplicationSource.text(of: "LyricsX/Component/AppDelegate.swift")
}

@Test
func settingsLoadBeforePlaybackCoordinatorStarts() throws {
    let body = try ApplicationSource.functionBody(named: "applicationDidFinishLaunching", in: try appDelegateSource())
    let runtimeConfigure = try #require(body.range(of: "LyricsAppRuntime.configure("))
    let sandboxMigration = try #require(body.range(of: "migrateFromSandboxIfNeeded()"))
    let sourceOrderingMigration = try #require(body.range(of: "migrateSourceOrderingModeIfNeeded()"))
    let defaultsRegistration = try #require(body.range(of: "registerUserDefaults()"))
    let settingsLoad = try #require(body.range(of: "loadSettings()"))
    let playbackCoordinator = try #require(body.range(of: "let controller = lyricsPlayback"))
    let playbackStart = try #require(body.range(of: "controller.start()"))

    #expect(runtimeConfigure.lowerBound < sandboxMigration.lowerBound)
    #expect(sandboxMigration.lowerBound < settingsLoad.lowerBound)
    #expect(sourceOrderingMigration.lowerBound < settingsLoad.lowerBound)
    #expect(defaultsRegistration.lowerBound < settingsLoad.lowerBound)
    #expect(settingsLoad.lowerBound < playbackCoordinator.lowerBound)
    #expect(playbackCoordinator.lowerBound < playbackStart.lowerBound)
}

@Test
func quittingWritesPendingChanges() throws {
    let body = try ApplicationSource.functionBody(named: "applicationWillTerminate", in: try appDelegateSource())
    #expect(body.contains("flushSynchronously()"))
}
