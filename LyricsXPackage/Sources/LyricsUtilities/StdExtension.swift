import Foundation

public extension Comparable {
    func clamped(to limit: ClosedRange<Self>) -> Self {
        return min(max(self, limit.lowerBound), limit.upperBound)
    }

    func clamped(to limit: PartialRangeThrough<Self>) -> Self {
        return min(self, limit.upperBound)
    }

    func clamped(to limit: PartialRangeFrom<Self>) -> Self {
        return max(self, limit.lowerBound)
    }
}

public extension Strideable {
    func clamped(to limit: Range<Self>) -> Self {
        guard !limit.isEmpty else {
            preconditionFailure("Range cannot be empty")
        }
        let upperBound = limit.upperBound.advanced(by: -1)
        return min(max(self, limit.lowerBound), upperBound)
    }

    func clamped(to limit: PartialRangeUpTo<Self>) -> Self {
        let upperBound = limit.upperBound.advanced(by: -1)
        return min(self, upperBound)
    }
}

// MARK: - Range

public extension NSString {
    var fullRange: NSRange {
        return NSRange(location: 0, length: length)
    }
}

public extension String {
    var fullRange: NSRange {
        return NSRange(location: 0, length: utf16.count)
    }
}

public extension NSAttributedString {
    var fullRange: NSRange {
        return NSRange(location: 0, length: length)
    }
}

public extension CharacterSet {
    static let hiragana = CharacterSet(charactersIn: "\u{3040}" ..< "\u{30a0}")
    static let katakana = CharacterSet(charactersIn: "\u{30a0}" ..< "\u{3100}")
    static let kana = CharacterSet(charactersIn: "\u{3040}" ..< "\u{3100}")
}
