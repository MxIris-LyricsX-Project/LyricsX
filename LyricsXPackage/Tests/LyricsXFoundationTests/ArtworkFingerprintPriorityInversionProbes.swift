import CoreGraphics
import Foundation
import ImageIO
import MachO
import OSLog
import Testing
import UniformTypeIdentifiers
@testable import LyricsXFoundation

// Cover fingerprinting under Thread Performance Checker. Drawing a large JPEG
// into the fingerprint's small bitmaps makes ImageIO decode it in hardware,
// and the drawing thread waits on a thread of the decoder's that runs below
// User-initiated. The scorer fingerprints downloaded covers inside tasks a
// track change or the lyrics panel started, at User-initiated priority, so
// the checker reported "[Internal] Thread running at User-initiated
// quality-of-service class waiting on a lower QoS thread". The synchronous
// `ArtworkFingerprint(image:)` in this test's place is red on every run, and
// green with the same covers encoded as PNG, which skips the hardware decoder.
//
// The checker has to be in the process from launch. `xcodebuild test` puts it
// there; it only has to be told to write its reports where the test reads
// them. Without the checker the suite is skipped.
//
//   TEST_RUNNER_PERFC_LOG_REPORTS_TO_OSLOG=1 xcodebuild test \
//       -scheme LyricsXPackage-Package -destination platform=macOS \
//       -only-testing LyricsXFoundationTests/ArtworkFingerprintPriorityInversionProbes
//
// Under `swift test` the checker would have to be inserted by hand
// (`DYLD_INSERT_LIBRARIES=/usr/lib/libRPAC.dylib`, with
// `PERFC_LOG_REPORTS_TO_OSLOG=1`); that has not been tried.

@Suite(
    "Cover fingerprinting under Thread Performance Checker",
    .enabled(if: ThreadPerformanceChecker.isLoaded, "needs /usr/lib/libRPAC.dylib inserted at launch")
)
struct ArtworkFingerprintPriorityInversionProbes {
    @Test("fingerprinting a downloaded cover from a user-initiated task waits on no lower-QoS thread")
    func fingerprintingFromAUserInitiatedTask() async throws {
        // Covers fingerprinted side by side, as the scorer does with the
        // candidates' downloads: the hardware decoder takes them one at a
        // time, so the others wait on it. Each is decoded once — a decoded
        // image is cached.
        let covers = try (0 ..< 16).map { coverIndex in
            try #require(CatalogueCover.decodableJPEG(edge: 1200 + coverIndex * 25, seed: UInt64(coverIndex)))
        }
        let startDate = Date()

        let fingerprints = await withTaskGroup(of: ArtworkFingerprint?.self) { taskGroup in
            for cover in covers {
                taskGroup.addTask(priority: .userInitiated) {
                    await ArtworkFingerprint.computed(from: cover)
                }
            }
            return await taskGroup.reduce(into: []) { $0.append($1) }
        }

        #expect(fingerprints.allSatisfy { $0 != nil })
        let reports = try ThreadPerformanceChecker.priorityInversionReports(since: startDate)
        #expect(reports.isEmpty, "Thread Performance Checker reported:\n\(reports.joined(separator: "\n"))")
    }
}

/// Thread Performance Checker as Xcode runs it: `/usr/lib/libRPAC.dylib`,
/// inserted at launch, writing its reports to the process's own log
/// (`com.apple.runtime-issues`, category Hang Risk) when
/// `PERFC_LOG_REPORTS_TO_OSLOG` is set.
enum ThreadPerformanceChecker {
    static var isLoaded: Bool {
        (0 ..< _dyld_image_count()).contains { imageIndex in
            _dyld_get_image_name(imageIndex).map { String(cString: $0).hasSuffix("/libRPAC.dylib") } ?? false
        }
    }

    /// Every report since `startDate` of a thread waiting on one at a lower QoS.
    static func priorityInversionReports(since startDate: Date) throws -> [String] {
        let store = try OSLogStore(scope: .currentProcessIdentifier)
        return try store.getEntries(at: store.position(date: startDate))
            .compactMap { $0 as? OSLogEntryLog }
            .map(\.composedMessage)
            .filter { $0.contains("waiting on a lower QoS thread") || $0.contains("priority inversion") }
    }
}

/// A cover the way a catalogue serves it: a large baseline JPEG of a busy
/// picture, which ImageIO decodes lazily, and in hardware, when it is first
/// drawn.
private enum CatalogueCover {
    static func decodableJPEG(edge: Int, seed: UInt64) -> CGImage? {
        var randomNumberGenerator = SeededRandomNumberGenerator(seed: seed)
        var pixels = [UInt8](repeating: 255, count: edge * edge * 4)
        for row in 0 ..< edge {
            for column in 0 ..< edge {
                let pixelIndex = (row * edge + column) * 4
                let noise = UInt8.random(in: 0 ... 63, using: &randomNumberGenerator)
                pixels[pixelIndex] = UInt8(truncatingIfNeeded: row * 255 / edge) &+ noise
                pixels[pixelIndex + 1] = UInt8(truncatingIfNeeded: column * 255 / edge) &+ noise
                pixels[pixelIndex + 2] = UInt8(truncatingIfNeeded: (row + column) * 127 / edge) &+ noise
            }
        }
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let provider = CGDataProvider(data: Data(pixels) as CFData),
              let image = CGImage(
                  width: edge,
                  height: edge,
                  bitsPerComponent: 8,
                  bitsPerPixel: 32,
                  bytesPerRow: edge * 4,
                  space: colorSpace,
                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                  provider: provider,
                  decode: nil,
                  shouldInterpolate: false,
                  intent: .defaultIntent
              )
        else {
            return nil
        }

        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        guard CGImageDestinationFinalize(destination),
              let source = CGImageSourceCreateWithData(data, nil)
        else {
            return nil
        }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }
}

private struct SeededRandomNumberGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed &+ 0x9E37_79B9_7F4A_7C15
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        return mixed ^ (mixed >> 31)
    }
}
