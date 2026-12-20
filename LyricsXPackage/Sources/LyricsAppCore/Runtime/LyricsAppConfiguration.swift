import Foundation
@_exported import GenericID

/// Process-level identifiers that differ between Debug and Release builds.
///
/// The host app passes `.development` or `.production` from its own `#if DEBUG`
/// check via `LyricsAppRuntime.configure(configuration:environment:)`, avoiding
/// SwiftPM target build-configuration assumptions.
public struct LyricsAppConfiguration: Sendable, Equatable {
    public let bundleIdentifier: String
    public let groupIdentifier: String
    public let sharedSuiteName: String
    public let helperIdentifier: String
    public let errorDomain: String

    public init(
        bundleIdentifier: String,
        groupIdentifier: String,
        sharedSuiteName: String,
        helperIdentifier: String,
        errorDomain: String
    ) {
        self.bundleIdentifier = bundleIdentifier
        self.groupIdentifier = groupIdentifier
        self.sharedSuiteName = sharedSuiteName
        self.helperIdentifier = helperIdentifier
        self.errorDomain = errorDomain
    }

    public static let development = LyricsAppConfiguration(
        bundleIdentifier: "dev.JH.LyricsX",
        groupIdentifier: "D5Q73692VW.group.dev.JH.LyricsX",
        sharedSuiteName: "dev.JH.LyricsX.shared",
        helperIdentifier: "dev.JH.LyricsXHelper",
        errorDomain: "dev.JH.LyricsX"
    )

    public static let production = LyricsAppConfiguration(
        bundleIdentifier: "com.JH.LyricsX",
        groupIdentifier: "D5Q73692VW.group.com.JH.LyricsX",
        sharedSuiteName: "com.JH.LyricsX.shared",
        helperIdentifier: "com.JH.LyricsXHelper",
        errorDomain: "com.JH.LyricsX"
    )

    /// Selects `.development` or `.production` from a process bundle identifier
    /// when `LyricsAppRuntime.configure(...)` has not run yet (for example, if
    /// an out-of-band `AppIntent` wakes up before `applicationDidFinishLaunching`).
    public static func defaultConfiguration(
        forBundleIdentifier bundleIdentifier: String? = Bundle.main.bundleIdentifier
    ) -> LyricsAppConfiguration {
        if bundleIdentifier?.hasPrefix("dev.") == true {
            return .development
        }
        return .production
    }
}
