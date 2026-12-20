import Foundation

/// The list of apps the system-wide now playing player follows
/// (`Settings.Lab.systemWideNowPlayingAppList`), as the Lab page's sheet
/// edits it.
///
/// The sheet stores the list after every change, so the player follows an
/// added or removed app at once; the old sheet stored it only when it was
/// closed. Lists written by earlier versions may repeat an app, which the
/// sheet shows, and stores, once.
public enum NowPlayingApplicationListPolicy {
    /// The apps in `storedList`, each once, in the order first listed.
    public static func applications(in storedList: [String]) -> [String] {
        var seenBundleIdentifiers = Set<String>()
        return storedList.filter { !$0.isEmpty && seenBundleIdentifiers.insert($0).inserted }
    }

    /// The list to store after adding `bundleIdentifiers`: the apps not yet
    /// listed go at the end, in the order given. `nil` when it would store
    /// what is stored already.
    public static func list(adding bundleIdentifiers: [String], to storedList: [String]) -> [String]? {
        let newList = applications(in: storedList + bundleIdentifiers)
        return newList == storedList ? nil : newList
    }

    /// The list to store after removing `bundleIdentifiers`, or `nil` when it
    /// would store what is stored already.
    public static func list(removing bundleIdentifiers: Set<String>, from storedList: [String]) -> [String]? {
        let newList = applications(in: storedList).filter { !bundleIdentifiers.contains($0) }
        return newList == storedList ? nil : newList
    }
}
