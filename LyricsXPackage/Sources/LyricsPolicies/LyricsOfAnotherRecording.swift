import LyricsKit

/// Two lengths further apart than this share of the longer one belong to two
/// recordings of a song: a live take, a remix, a cut. LyricsKit leaves out its
/// own bonuses by the same share (`anotherRecordingLengthTolerance` in
/// `Lyrics+Quality.swift`); change both together.
private let anotherRecordingLengthTolerance = 0.12

extension Lyrics {
    /// Whether the lyrics' length says they were timed to another recording than
    /// the one they were searched for, so that their times fit it nowhere. Not
    /// when either length is unknown: that proves nothing.
    public var isOfAnotherRecording: Bool {
        guard let length, length > 0,
              let searchDuration = metadata.request?.duration, searchDuration > 0 else {
            return false
        }
        return abs(length - searchDuration) / max(length, searchDuration) > anotherRecordingLengthTolerance
    }
}
