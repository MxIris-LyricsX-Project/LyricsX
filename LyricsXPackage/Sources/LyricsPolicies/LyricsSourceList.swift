import Foundation
import LyricsKit

/// The Lyrics Sources settings page's list: every lyrics source this build
/// knows, in the user's priority order, each with its switch.
///
/// The page edits a copy and writes ``storedPriorityOrder`` and
/// ``disabledSourceIdentifiers`` back to the settings after each change. The
/// order is stored as display names, the form `LyricsSourcePriorityOrder` has
/// always had; the switches as `LyricsProviders.ServiceID` raw values (see
/// ``LyricsSourceSwitches``).
public struct LyricsSourceList: Equatable, Sendable {
    /// The sources in priority order: the stored order first, then any source
    /// it does not name yet, in LyricsKit's order. Names this build does not
    /// know are left out, as the old Source pane left them out.
    public private(set) var sources: [LyricsProviders.ServiceID]

    public private(set) var switches: LyricsSourceSwitches

    public init(storedPriorityOrder: [String], disabledSourceIdentifiers: [String]) {
        var sources = storedPriorityOrder.compactMap { displayName in
            LyricsProviders.ServiceID.allCases.first { $0.displayName == displayName }
        }
        var seenSources = Set<LyricsProviders.ServiceID>()
        sources = sources.filter { seenSources.insert($0).inserted }
        sources += LyricsProviders.ServiceID.allCases.filter { !seenSources.contains($0) }
        self.sources = sources
        switches = LyricsSourceSwitches(disabledSourceIdentifiers: disabledSourceIdentifiers)
    }

    /// What `LyricsSourcePriorityOrder` stores for this list.
    public var storedPriorityOrder: [String] {
        sources.map(\.displayName)
    }

    /// What `DisabledLyricsSources` stores for this list.
    public var disabledSourceIdentifiers: [String] {
        switches.disabledSourceIdentifiers
    }

    /// Whether rows can be dragged to another place. Reordering means nothing
    /// in a mode that ignores the order; the switches stay usable in every
    /// mode.
    public static func canReorder(in mode: LyricsSourceOrderingMode) -> Bool {
        mode.usesSourcePriorityOrder
    }

    /// Moves the dragged rows into the gap above row `destination`
    /// (`sources.count` is the gap below the last row), the way SwiftUI's
    /// `onMove` reports a drag. The list is single-selection, so one row moves
    /// at a time.
    ///
    /// - Returns: whether the order changed; never in a mode that ignores it.
    @discardableResult
    public mutating func moveSources(fromOffsets offsets: IndexSet, toOffset destination: Int, in mode: LyricsSourceOrderingMode) -> Bool {
        guard Self.canReorder(in: mode),
              offsets.count == 1,
              let sourceRow = offsets.first,
              let reorderedNames = LyricsSourceOrderingPolicy.reorderedSources(
                  storedPriorityOrder,
                  movingRowAt: sourceRow,
                  toDropRow: destination
              ),
              reorderedNames != storedPriorityOrder
        else {
            return false
        }
        sources = Self(storedPriorityOrder: reorderedNames, disabledSourceIdentifiers: []).sources
        return true
    }

    public func isEnabled(_ source: LyricsProviders.ServiceID) -> Bool {
        switches.isEnabled(source)
    }

    public mutating func setEnabled(_ isEnabled: Bool, for source: LyricsProviders.ServiceID) {
        switches.setEnabled(isEnabled, for: source)
    }
}
