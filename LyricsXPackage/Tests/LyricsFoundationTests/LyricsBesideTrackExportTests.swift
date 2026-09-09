import Foundation
import Testing
@testable import LyricsPolicies

private let trackFile = URL(fileURLWithPath: "/Users/someone/Music/Album/Song.m4a")
private let besideTrackLRC = URL(fileURLWithPath: "/Users/someone/Music/Album/Song.lrc")
private let besideTrackLRCX = URL(fileURLWithPath: "/Users/someone/Music/Album/Song.lrcx")

private func plan(_ format: LyricsBesideTrackExport.Format, existing: Set<URL> = []) -> LyricsBesideTrackExport.Plan {
    LyricsBesideTrackExport.plan(format: format, trackFileURL: trackFile, existingFile: { existing.contains($0) })
}

@Test
func exportWritesBesideTheTrackUnderItsName() {
    #expect(plan(.lrc).fileURL == besideTrackLRC)
    #expect(plan(.lrcx).fileURL == besideTrackLRCX)
}

/// Only a file of the same name asks first; the other format beside the
/// track is left alone.
@Test
func onlyAFileOfTheSameNameIsReplaced() {
    #expect(!plan(.lrc).replacesExistingFile)
    #expect(!plan(.lrc, existing: [besideTrackLRCX]).replacesExistingFile)
    #expect(plan(.lrc, existing: [besideTrackLRC]).replacesExistingFile)
    #expect(!plan(.lrcx, existing: [besideTrackLRC]).replacesExistingFile)
    #expect(plan(.lrcx, existing: [besideTrackLRCX]).replacesExistingFile)
}
