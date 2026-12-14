import Dependencies
import DependenciesMacros

// Neither entry has a `testValue`: a test that forgets to inject one fails
// loudly instead of quietly sharing one instance with the tests running beside
// it. Inject `SettingsAccess.preview` and its `snapshot`.
extension DependencyValues {
    /// The settings model, for main-thread code.
    @DependencyEntry(
        liveValue: MainActor.assumeIsolated { SettingsAccess.shared },
        previewValue: MainActor.assumeIsolated { SettingsAccess.preview }
    )
    public var settings: SettingsAccess

    /// The latest settings as plain values, for code on any queue.
    @DependencyEntry(
        liveValue: SettingsSnapshotReader.live,
        previewValue: SettingsSnapshotReader()
    )
    public var settingsSnapshot: SettingsSnapshotReader
}
