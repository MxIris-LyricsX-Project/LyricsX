import Foundation
import QuartzCore
@_exported import SwiftCF

public extension DispatchQueue {
    private static let lyricsDisplayKey = DispatchSpecificKey<Bool>()

    static let lyricsDisplay: DispatchQueue = {
        let queue = DispatchQueue(label: "LyricsDisplay")
        queue.setSpecific(key: lyricsDisplayKey, value: true)
        return queue
    }()

    static var isOnLyricsDisplay: Bool {
        DispatchQueue.getSpecific(key: lyricsDisplayKey) == true
    }
}

public func performOnLyricsDisplayQueue<Result>(_ action: () throws -> Result) rethrows -> Result {
    if DispatchQueue.isOnLyricsDisplay {
        return try action()
    }
    return try DispatchQueue.lyricsDisplay.sync(execute: action)
}

public extension CAMediaTimingFunction {
    static let mystery = CAMediaTimingFunction(controlPoints: 0.2, 0.1, 0.2, 1)
    static let swiftOut = CAMediaTimingFunction(controlPoints: 0.4, 0.0, 0.2, 1)
}

public func log(_ message: @autoclosure () -> String, file: String = #file, line: UInt = #line) {
    let fileName = (file as NSString).lastPathComponent
    // Adding prefix to distinguish from ton of AppleEvent error log.
    NSLog("CustomLog:\(fileName):\(line): \(message())")
}
