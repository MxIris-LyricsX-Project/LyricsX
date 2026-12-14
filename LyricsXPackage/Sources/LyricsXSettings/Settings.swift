import Foundation
import MetaCodable
import Observation
import OSToolbox
import UIFoundationSettings

/// The preferences the user sets in the settings window and the status menu,
/// kept in `~/Library/Application Support/<bundle identifier>/Settings.json`.
///
/// Main-thread code reaches it through `@Dependency(\.settings)`; code on any
/// other queue reads ``SettingsSnapshot`` through `@Dependency(\.settingsSnapshot)`
/// and never touches this object. Write it on the main thread only.
///
/// Each branch is a struct, so a nested write such as
/// `settings.desktopLyrics.desktopLyricsEnabled = false` is a write to the
/// branch property itself: the store's observation sees it and saves, and the
/// branch's `didSet` refreshes the snapshot before the write returns.
@Observable
@Codable
public final class Settings {
    @Default(General.default)
    public var general: General = .default {
        didSet { notifyChangeRelay() }
    }

    @Default(DesktopLyrics.default)
    public var desktopLyrics: DesktopLyrics = .default {
        didSet { notifyChangeRelay() }
    }

    @Default(LyricsWindow.default)
    public var lyricsWindow: LyricsWindow = .default {
        didSet { notifyChangeRelay() }
    }

    @Default(MenuBar.default)
    public var menuBar: MenuBar = .default {
        didSet { notifyChangeRelay() }
    }

    @Default(Filter.default)
    public var filter: Filter = .default {
        didSet { notifyChangeRelay() }
    }

    @Default(LyricsSources.default)
    public var lyricsSources: LyricsSources = .default {
        didSet { notifyChangeRelay() }
    }

    @Default(Translation.default)
    public var translation: Translation = .default {
        didSet { notifyChangeRelay() }
    }

    @Default(Lab.default)
    public var lab: Lab = .default {
        didSet { notifyChangeRelay() }
    }

    /// Set only on the model the store adopted, so decoding a model elsewhere
    /// — a test fixture, a payload being checked — never touches the live
    /// snapshot. Decoding assigns every branch and so runs every `didSet`.
    @ObservationIgnored
    @IgnoreCoding
    var changeRelay: SettingsChangeRelay?

    public init() {}

    private func notifyChangeRelay() {
        guard let changeRelay else { return }
        let snapshot = SettingsSnapshot(self)
        // Only the live model has a relay, and preferences are written on the
        // main thread only: a write from anywhere else would race every reader
        // of the model, so it traps here rather than corrupting state quietly.
        MainActor.assumeIsolated {
            changeRelay.settingsDidChange(snapshot)
        }
    }

    /// The directory under Application Support the settings file lives in: the
    /// bundle identifier, so the Debug build (`dev.JH.LyricsX`) and the Release
    /// build (`com.JH.LyricsX`) keep their settings apart, as their two
    /// `UserDefaults` domains did.
    public static var applicationDirectoryName: String {
        applicationDirectoryName(bundleIdentifier: Bundle.main.bundleIdentifier)
    }

    /// The directory for a process with `bundleIdentifier`. A process without
    /// one — a test runner — gets a directory of its own, never one of the
    /// app's: a write through the live settings there must not land in a
    /// user's real settings.
    static func applicationDirectoryName(bundleIdentifier: String?) -> String {
        bundleIdentifier ?? "LyricsXSettings.Unbundled"
    }

    /// `~/Library/Application Support/<applicationDirectoryName>/Settings.json`,
    /// the file ``store`` keeps the settings in.
    public static var settingsFileURL: URL {
        URL.applicationSupportDirectory
            .appending(path: applicationDirectoryName, directoryHint: .isDirectory)
            .appending(path: "Settings.json")
    }

    @MainActor
    public static let store = SettingsStore(
        defaultValue: Settings(),
        storage: FileSystemSettingsStorage(fileURL: settingsFileURL)
    )
}

extension Settings: PersistentSettings {
    /// Reads every encoded branch, so the store's one observation sees a write
    /// to any of them. Keep in step with the branches above: a branch left out
    /// still encodes, but a change to it alone never triggers a save.
    @MainActor
    public func accessPersistedValues() {
        _ = general
        _ = desktopLyrics
        _ = lyricsWindow
        _ = menuBar
        _ = filter
        _ = lyricsSources
        _ = translation
        _ = lab
    }
}
