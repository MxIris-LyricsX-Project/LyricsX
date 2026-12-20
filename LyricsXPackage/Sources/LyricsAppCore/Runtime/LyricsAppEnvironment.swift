import Foundation

/// Host-shell capabilities injected into `LyricsAppCore` so the package stays
/// decoupled from shell-only dependencies (such as `OpenCC` and `NSApplication`).
public struct LyricsAppEnvironment: Sendable {
    public var convertChineseText: @Sendable (String) -> String
    public var terminateApplication: @Sendable () -> Void

    public init(
        convertChineseText: @escaping @Sendable (String) -> String = { $0 },
        terminateApplication: @escaping @Sendable () -> Void = {}
    ) {
        self.convertChineseText = convertChineseText
        self.terminateApplication = terminateApplication
    }
}
