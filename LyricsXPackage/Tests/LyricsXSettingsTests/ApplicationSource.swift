import Foundation

/// The app target's sources, read as text.
///
/// The app target has no tests, so where a page, `AppDelegate` or
/// `AppController` wires a setting to what it drives, the tests read the
/// wiring from the source and lock it there.
enum ApplicationSource {
    /// `LyricsX/`, from this file's place in the repository.
    static let repositoryURL = URL(filePath: #filePath)
        .deletingLastPathComponent() // ApplicationSource.swift
        .deletingLastPathComponent() // LyricsXSettingsTests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent() // LyricsXPackage

    struct FunctionNotFound: Error, CustomStringConvertible {
        let name: String

        var description: String { "no func \(name) with a body" }
    }

    /// The text of the file at `relativePath` under `LyricsX/`.
    static func text(of relativePath: String) throws -> String {
        try String(contentsOf: repositoryURL.appending(path: relativePath), encoding: .utf8)
    }

    /// The text between the braces of the first `func <name>` in `source`.
    static func functionBody(named name: String, in source: String) throws -> Substring {
        guard let declaration = source.range(of: "func \(name)"),
              let openingBrace = source[declaration.upperBound...].firstIndex(of: "{")
        else {
            throw FunctionNotFound(name: name)
        }
        var depth = 0
        var index = openingBrace
        while index < source.endIndex {
            switch source[index] {
            case "{":
                depth += 1
            case "}":
                depth -= 1
                if depth == 0 {
                    return source[source.index(after: openingBrace)..<index]
                }
            default:
                break
            }
            index = source.index(after: index)
        }
        throw FunctionNotFound(name: name)
    }
}
