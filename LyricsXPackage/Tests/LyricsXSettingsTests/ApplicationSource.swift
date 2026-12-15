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

    struct ExpressionNotFound: Error, CustomStringConvertible {
        let start: String

        var description: String { "no expression starting with \(start)" }
    }

    /// The paths of the Swift files directly in `directory` under `LyricsX/`,
    /// relative to `LyricsX/`, in name order.
    static func swiftFiles(in directory: String) throws -> [String] {
        let directoryURL = repositoryURL.appending(path: directory, directoryHint: .isDirectory)
        return try FileManager.default.contentsOfDirectory(atPath: directoryURL.path)
            .filter { $0.hasSuffix(".swift") }
            .sorted()
            .map { "\(directory)/\($0)" }
    }

    /// `source` with its comments blanked out, so a guard never matches code
    /// that only a comment mentions. String literals are kept, including any
    /// `//` inside them; a comment's line breaks are kept too.
    static func removingComments(from source: String) -> String {
        enum State {
            case code
            case lineComment
            case blockComment(depth: Int)
            case string(isMultiline: Bool)
        }
        let characters = Array(source)
        var result = ""
        result.reserveCapacity(characters.count)
        var state = State.code
        var index = 0
        func startsWith(_ text: String, at position: Int) -> Bool {
            let textCharacters = Array(text)
            guard position + textCharacters.count <= characters.count else { return false }
            return Array(characters[position ..< position + textCharacters.count]) == textCharacters
        }
        while index < characters.count {
            let character = characters[index]
            switch state {
            case .code:
                if startsWith("//", at: index) {
                    state = .lineComment
                    index += 2
                } else if startsWith("/*", at: index) {
                    state = .blockComment(depth: 1)
                    index += 2
                } else if startsWith("\"\"\"", at: index) {
                    state = .string(isMultiline: true)
                    result.append("\"\"\"")
                    index += 3
                } else {
                    if character == "\"" {
                        state = .string(isMultiline: false)
                    }
                    result.append(character)
                    index += 1
                }
            case .lineComment:
                if character == "\n" {
                    state = .code
                    result.append(character)
                }
                index += 1
            case .blockComment(let depth):
                if startsWith("*/", at: index) {
                    state = depth == 1 ? .code : .blockComment(depth: depth - 1)
                    index += 2
                } else if startsWith("/*", at: index) {
                    state = .blockComment(depth: depth + 1)
                    index += 2
                } else {
                    if character == "\n" {
                        result.append(character)
                    }
                    index += 1
                }
            case .string(let isMultiline):
                if character == "\\", index + 1 < characters.count {
                    result.append(character)
                    result.append(characters[index + 1])
                    index += 2
                } else if isMultiline, startsWith("\"\"\"", at: index) {
                    state = .code
                    result.append("\"\"\"")
                    index += 3
                } else {
                    if !isMultiline, character == "\"" || character == "\n" {
                        state = .code
                    }
                    result.append(character)
                    index += 1
                }
            }
        }
        return result
    }

    /// The view expression that starts with the first `start` in `source`:
    /// the call with its arguments and trailing closures, and every modifier
    /// chained on it (`.disabled(…)`, `.background { … }`), so a guard can
    /// tell which view a modifier is on. Pass comment-free source.
    static func viewExpression(startingWith start: String, in source: String) throws -> Substring {
        guard let startRange = source.range(of: start) else {
            throw ExpressionNotFound(start: start)
        }
        var index = startRange.upperBound
        // The rest of the call itself: an argument list whose opening
        // parenthesis `start` may already include, then trailing closures.
        if start.hasSuffix("(") {
            index = try indexAfterGroup(opening: "(", closing: ")", in: source, from: source.index(before: index), start: start)
        } else if start.hasSuffix("{") {
            index = try indexAfterGroup(opening: "{", closing: "}", in: source, from: source.index(before: index), start: start)
        }
        while true {
            let next = source[index...].firstIndex { !$0.isWhitespace } ?? source.endIndex
            guard next < source.endIndex else { break }
            switch source[next] {
            case "(":
                index = try indexAfterGroup(opening: "(", closing: ")", in: source, from: next, start: start)
            case "{":
                index = try indexAfterGroup(opening: "{", closing: "}", in: source, from: next, start: start)
            case ".":
                // A modifier: `.name`, then its arguments and closures in the
                // next rounds.
                var nameEnd = source.index(after: next)
                while nameEnd < source.endIndex, source[nameEnd].isLetter || source[nameEnd].isNumber || source[nameEnd] == "_" {
                    nameEnd = source.index(after: nameEnd)
                }
                guard nameEnd > source.index(after: next) else {
                    return source[startRange.lowerBound ..< index]
                }
                index = nameEnd
            default:
                return source[startRange.lowerBound ..< index]
            }
        }
        return source[startRange.lowerBound ..< index]
    }

    /// The text inside the braces that `start`, ending in `{`, opens at its
    /// first occurrence in `source`: a closure's body without what follows it.
    static func closureBody(startingWith start: String, in source: String) throws -> Substring {
        guard start.hasSuffix("{"), let startRange = source.range(of: start) else {
            throw ExpressionNotFound(start: start)
        }
        let openingBrace = source.index(before: startRange.upperBound)
        let end = try indexAfterGroup(opening: "{", closing: "}", in: source, from: openingBrace, start: start)
        return source[startRange.upperBound ..< source.index(before: end)]
    }

    /// The index after the group whose opening character is at `openingIndex`,
    /// skipping string literals.
    private static func indexAfterGroup(
        opening: Character,
        closing: Character,
        in source: String,
        from openingIndex: String.Index,
        start: String
    ) throws -> String.Index {
        var depth = 0
        var index = openingIndex
        var isInString = false
        while index < source.endIndex {
            let character = source[index]
            if isInString {
                if character == "\\" {
                    index = source.index(after: index)
                } else if character == "\"" {
                    isInString = false
                }
            } else if character == "\"" {
                isInString = true
            } else if character == opening {
                depth += 1
            } else if character == closing {
                depth -= 1
                if depth == 0 {
                    return source.index(after: index)
                }
            }
            index = source.index(after: index)
        }
        throw ExpressionNotFound(start: start)
    }

    /// The body of the first `init` declared after `final class <typeName>` in
    /// `source`, or `nil` when the class declares none before the next type.
    static func initializerBody(ofClass typeName: String, in source: String) throws -> Substring? {
        guard let declaration = source.range(of: "final class \(typeName)") else {
            throw ExpressionNotFound(start: "final class \(typeName)")
        }
        let rest = source[declaration.upperBound...]
        let nextType = rest.firstMatch(of: /\n(?:final class|class|struct|enum|extension|private extension)[ ]/)?.range.lowerBound ?? rest.endIndex
        guard let initializer = rest[..<nextType].firstMatch(of: /\binit\(/),
              let openingBrace = rest[initializer.range.upperBound...].firstIndex(of: "{")
        else {
            return nil
        }
        let end = try indexAfterGroup(opening: "{", closing: "}", in: source, from: openingBrace, start: "init of \(typeName)")
        return source[source.index(after: openingBrace) ..< source.index(before: end)]
    }
}
