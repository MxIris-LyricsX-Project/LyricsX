import Foundation
@_exported import GenericID

/// Process-level identifiers that differ between Debug and Release builds.
///
/// The host app passes `.development` or `.production` from its own `#if DEBUG`
/// check via `LyricsAppRuntime.configure(configuration:environment:)`, avoiding
/// SwiftPM target build-configuration assumptions.
public struct LyricsAppConfiguration: Sendable, Equatable {
    public let groupIdentifier: String
    public let sharedSuiteName: String
    public let helperIdentifier: String
    public let errorDomain: String

    public init(
        groupIdentifier: String,
        sharedSuiteName: String,
        helperIdentifier: String,
        errorDomain: String
    ) {
        self.groupIdentifier = groupIdentifier
        self.sharedSuiteName = sharedSuiteName
        self.helperIdentifier = helperIdentifier
        self.errorDomain = errorDomain
    }

    public static let development = LyricsAppConfiguration(
        groupIdentifier: "D5Q73692VW.group.dev.JH.LyricsX",
        sharedSuiteName: "dev.JH.LyricsX.shared",
        helperIdentifier: "dev.JH.LyricsXHelper",
        errorDomain: "dev.JH.LyricsX"
    )

    public static let production = LyricsAppConfiguration(
        groupIdentifier: "D5Q73692VW.group.com.JH.LyricsX",
        sharedSuiteName: "com.JH.LyricsX.shared",
        helperIdentifier: "com.JH.LyricsXHelper",
        errorDomain: "com.JH.LyricsX"
    )
}
