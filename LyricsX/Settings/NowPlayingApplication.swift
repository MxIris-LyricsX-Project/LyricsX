import AppKit
import UniformTypeIdentifiers

/// An app as the settings show it: its name and icon, found from its bundle
/// identifier, or from where it is on disk.
///
/// The list of apps the system-wide now playing player follows and the table
/// of offsets per player and output device both name their apps this way.
struct NowPlayingApplication: Hashable {
    let name: String
    let icon: NSImage
    let bundleIdentifier: String

    init?(url: URL) {
        guard let bundle = Bundle(url: url), let bundleIdentifier = bundle.bundleIdentifier else { return nil }
        self.name = FileManager.default.displayName(atPath: url.path)
        self.icon = NSWorkspace.shared.icon(forFile: url.path)
        self.bundleIdentifier = bundleIdentifier
    }

    init(bundleIdentifier: String) {
        self.bundleIdentifier = bundleIdentifier
        let resolvedURL = NowPlayingApplication.resolveApplicationURL(for: bundleIdentifier)
        if let resolvedURL {
            self.name = FileManager.default.displayName(atPath: resolvedURL.path)
            self.icon = NSWorkspace.shared.icon(forFile: resolvedURL.path)
        } else {
            self.name = bundleIdentifier
            self.icon = NSWorkspace.shared.icon(for: .applicationBundle)
        }
    }

    // MediaRemote reports the source app's bundle id as `<iOS-bid>.<TeamID>`
    // for iOS-on-Mac / iOS-embedded clients (10-char uppercase alphanumeric
    // suffix). Those identifiers never resolve via NSWorkspace, so we strip
    // the suffix to surface the wrapper macOS app's icon and display name —
    // purely a cosmetic fallback; the canonical bundleIdentifier stored on
    // the struct keeps the original value used by MediaRemote filtering.
    private static func resolveApplicationURL(for bundleIdentifier: String) -> URL? {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) {
            return url
        }
        if let stripped = stripTeamIdentifierSuffix(from: bundleIdentifier),
           let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: stripped) {
            return url
        }
        return nil
    }

    private static func stripTeamIdentifierSuffix(from bundleIdentifier: String) -> String? {
        guard let dotIndex = bundleIdentifier.lastIndex(of: ".") else { return nil }
        let suffix = bundleIdentifier[bundleIdentifier.index(after: dotIndex)...]
        guard suffix.count == 10,
              suffix.allSatisfy({ $0.isASCII && ($0.isUppercase || $0.isNumber) }) else {
            return nil
        }
        return String(bundleIdentifier[..<dotIndex])
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(bundleIdentifier)
    }

    static func == (leftApplication: NowPlayingApplication, rightApplication: NowPlayingApplication) -> Bool {
        return leftApplication.bundleIdentifier == rightApplication.bundleIdentifier
    }
}
