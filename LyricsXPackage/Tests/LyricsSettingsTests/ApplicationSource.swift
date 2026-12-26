import Foundation

/// The app target's sources, read as text.
///
/// The app target has no tests, so where a page, `AppDelegate` or
/// `LyricsPlaybackCoordinator` wires a setting to what it drives, the tests
/// read the wiring from the source and lock it there.
///
/// `text(of:)` reads every Swift file with its comments left out, so no guard
/// can be satisfied by wiring that only a comment mentions, and a guard written
/// later cannot forget to leave them out. The helpers that find a function, a
/// type, a closure or a view count braces and parentheses in code only,
/// skipping comments and string literals.
enum ApplicationSource {
    /// `LyricsX/`, from this file's place in the repository.
    static let repositoryURL = URL(filePath: #filePath)
        .deletingLastPathComponent() // ApplicationSource.swift
        .deletingLastPathComponent() // LyricsSettingsTests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent() // LyricsXPackage

    struct NotFound: Error, CustomStringConvertible {
        let what: String

        var description: String { "no \(what)" }
    }

    // MARK: - Files

    /// The text of the file at `relativePath` under `LyricsX/`: a Swift file
    /// with its comments left out (`removingComments(from:)`), any other file
    /// as it is.
    static func text(of relativePath: String) throws -> String {
        let text = try String(contentsOf: repositoryURL.appending(path: relativePath), encoding: .utf8)
        return relativePath.hasSuffix(".swift") ? removingComments(from: text) : text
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

    /// The paths of the Swift files in `directory` under `LyricsX/` and in
    /// its subdirectories, relative to `LyricsX/`, in path order.
    static func swiftFiles(under directory: String) throws -> [String] {
        let directoryURL = repositoryURL.appending(path: directory, directoryHint: .isDirectory)
        guard let enumerator = FileManager.default.enumerator(atPath: directoryURL.path) else {
            throw NotFound(what: "directory \(directory)")
        }
        return enumerator
            .compactMap { $0 as? String }
            .filter { $0.hasSuffix(".swift") }
            .sorted()
            .map { "\(directory)/\($0)" }
    }

    // MARK: - Reading Swift

    /// What a character of Swift source is part of.
    enum CharacterKind {
        case code
        case stringLiteral
        case comment
    }

    /// Walks `source` from `start`, which has to be in code, calling `visit`
    /// with each character and what it is part of, until `visit` returns
    /// `false` or the source ends.
    ///
    /// Knows line comments, nested block comments, and string literals —
    /// single-line, multiline and raw (`#"…"#`) — with the code interpolated
    /// into them, which is code again. A literal's delimiters and escapes
    /// count as the literal. Regex literals are not recognized; the app's
    /// sources have none.
    static func scan(
        _ source: String,
        from start: String.Index,
        visit: (String.Index, Character, CharacterKind) -> Bool
    ) {
        enum Context {
            case string(isMultiline: Bool, hashCount: Int)
            case interpolation(parenthesisDepth: Int)
        }
        var contexts: [Context] = []
        var index = start

        func hasPrefix(_ text: String, at position: String.Index) -> Bool {
            source[position...].hasPrefix(text)
        }
        /// Visits the next `count` characters as `kind`; `false` once the
        /// visitor stops.
        func visitCharacters(_ count: Int, as kind: CharacterKind) -> Bool {
            for _ in 0 ..< count where index < source.endIndex {
                guard visit(index, source[index], kind) else { return false }
                index = source.index(after: index)
            }
            return true
        }

        while index < source.endIndex {
            if case .string(let isMultiline, let hashCount)? = contexts.last {
                let hashes = String(repeating: "#", count: hashCount)
                let closingDelimiter = (isMultiline ? "\"\"\"" : "\"") + hashes
                if hasPrefix("\\" + hashes + "(", at: index) {
                    guard visitCharacters(hashCount + 2, as: .stringLiteral) else { return }
                    contexts.append(.interpolation(parenthesisDepth: 1))
                } else if hasPrefix("\\" + hashes, at: index) {
                    // The backslash, the hashes and the escaped character.
                    guard visitCharacters(hashCount + 2, as: .stringLiteral) else { return }
                } else if hasPrefix(closingDelimiter, at: index) {
                    guard visitCharacters(closingDelimiter.count, as: .stringLiteral) else { return }
                    contexts.removeLast()
                } else {
                    let character = source[index]
                    guard visitCharacters(1, as: .stringLiteral) else { return }
                    if character == "\n", !isMultiline {
                        // An unterminated literal ends with its line.
                        contexts.removeLast()
                    }
                }
                continue
            }

            if hasPrefix("//", at: index) {
                while index < source.endIndex, source[index] != "\n" {
                    guard visitCharacters(1, as: .comment) else { return }
                }
                continue
            }
            if hasPrefix("/*", at: index) {
                var depth = 0
                repeat {
                    if hasPrefix("/*", at: index) {
                        depth += 1
                        guard visitCharacters(2, as: .comment) else { return }
                    } else if hasPrefix("*/", at: index) {
                        depth -= 1
                        guard visitCharacters(2, as: .comment) else { return }
                    } else {
                        guard visitCharacters(1, as: .comment) else { return }
                    }
                } while depth > 0 && index < source.endIndex
                continue
            }

            // A string literal: any number of `#`, then one or three quotes.
            var quoteIndex = index
            while quoteIndex < source.endIndex, source[quoteIndex] == "#" {
                quoteIndex = source.index(after: quoteIndex)
            }
            if quoteIndex < source.endIndex, source[quoteIndex] == "\"" {
                let hashCount = source.distance(from: index, to: quoteIndex)
                let isMultiline = hasPrefix("\"\"\"", at: quoteIndex)
                guard visitCharacters(hashCount + (isMultiline ? 3 : 1), as: .stringLiteral) else { return }
                contexts.append(.string(isMultiline: isMultiline, hashCount: hashCount))
                continue
            }

            let character = source[index]
            if case .interpolation(let parenthesisDepth)? = contexts.last {
                if character == "(" {
                    contexts[contexts.count - 1] = .interpolation(parenthesisDepth: parenthesisDepth + 1)
                } else if character == ")" {
                    if parenthesisDepth == 1 {
                        // The parenthesis closing the interpolation belongs to
                        // the literal.
                        guard visitCharacters(1, as: .stringLiteral) else { return }
                        contexts.removeLast()
                        continue
                    }
                    contexts[contexts.count - 1] = .interpolation(parenthesisDepth: parenthesisDepth - 1)
                }
            }
            guard visitCharacters(1, as: .code) else { return }
        }
    }

    /// `source` with its comments left out, so a guard never matches code
    /// that only a comment mentions. String literals are kept, including any
    /// `//` inside them; a block comment's line breaks are kept too.
    static func removingComments(from source: String) -> String {
        var result = ""
        result.reserveCapacity(source.utf8.count)
        scan(source, from: source.startIndex) { _, character, kind in
            if kind != .comment || character == "\n" {
                result.append(character)
            }
            return true
        }
        return result
    }

    /// The first `character` in code at or after `start`.
    private static func firstCodeIndex(of character: Character, in source: String, from start: String.Index) -> String.Index? {
        var found: String.Index?
        scan(source, from: start) { index, scannedCharacter, kind in
            guard kind == .code, scannedCharacter == character else { return true }
            found = index
            return false
        }
        return found
    }

    /// The index after the group — `{…}`, `(…)` or `[…]` — whose opening
    /// character is at `openingIndex`, counting only the brackets in code.
    private static func indexAfterGroup(in source: String, from openingIndex: String.Index, what: @autoclosure () -> String) throws -> String.Index {
        let opening = source[openingIndex]
        let closing: Character = switch opening {
        case "{": "}"
        case "(": ")"
        case "[": "]"
        default: throw NotFound(what: "group at \(what())")
        }
        var depth = 0
        var end: String.Index?
        scan(source, from: openingIndex) { index, character, kind in
            guard kind == .code else { return true }
            if character == opening {
                depth += 1
            } else if character == closing {
                depth -= 1
                if depth == 0 {
                    end = source.index(after: index)
                    return false
                }
            }
            return true
        }
        guard let end else {
            throw NotFound(what: "end of \(what())")
        }
        return end
    }

    /// The text inside the group whose opening character is at
    /// `openingIndex`, without the group's brackets.
    private static func groupContents(in source: String, from openingIndex: String.Index, what: @autoclosure () -> String) throws -> Substring {
        let end = try indexAfterGroup(in: source, from: openingIndex, what: what())
        return source[source.index(after: openingIndex) ..< source.index(before: end)]
    }

    // MARK: - Functions and types

    /// The text between the braces of the first function named `name` in
    /// `source`.
    ///
    /// `name` is the function's whole name — `updateLyricsManager` finds
    /// `func updateLyricsManager(` or `func updateLyricsManager<`, never
    /// `func updateLyricsManagerLater(` — or the name with the start of its
    /// parameter list (`start(_ action:`), which then has to match exactly.
    static func functionBody(named name: String, in source: String) throws -> Substring {
        let namePattern = NSRegularExpression.escapedPattern(for: name)
        let followingPattern = name.contains("(") ? "" : #"(?=\s*[(<])"#
        guard let declaration = source.firstMatch(of: try Regex(#"\bfunc\s+"# + namePattern + followingPattern)),
              let openingBrace = firstCodeIndex(of: "{", in: source, from: declaration.range.upperBound)
        else {
            throw NotFound(what: "func \(name) with a body")
        }
        return try groupContents(in: source, from: openingBrace, what: "func \(name)")
    }

    /// The text between the braces of the first class, struct, enum or actor
    /// named `typeName` in `source`.
    static func typeBody(named typeName: String, in source: String) throws -> Substring {
        let namePattern = NSRegularExpression.escapedPattern(for: typeName)
        guard let declaration = source.firstMatch(of: try Regex(#"\b(?:class|struct|enum|actor)\s+"# + namePattern + #"\b"#)),
              let openingBrace = firstCodeIndex(of: "{", in: source, from: declaration.range.upperBound)
        else {
            throw NotFound(what: "type \(typeName)")
        }
        return try groupContents(in: source, from: openingBrace, what: "type \(typeName)")
    }

    /// Whether each position of `body`, the text inside a type's braces, is
    /// in code at the type's own level: outside every brace pair in it, so
    /// neither in a member's body nor in a nested type.
    private static func memberLevelIndices(of body: String) -> Set<String.Index> {
        var indices: Set<String.Index> = []
        var depth = 0
        scan(body, from: body.startIndex) { index, character, kind in
            guard kind == .code else { return true }
            if character == "{" {
                depth += 1
            } else if character == "}" {
                depth -= 1
            } else if depth == 0 {
                indices.insert(index)
            }
            return true
        }
        return indices
    }

    /// The bodies of every initializer `typeName` declares in `source`:
    /// `init(`, `init?(`, `init!(` and generic ones, convenience or not. Not
    /// those of nested types.
    static func initializerBodies(ofType typeName: String, in source: String) throws -> [Substring] {
        let body = String(try typeBody(named: typeName, in: source))
        let memberLevel = memberLevelIndices(of: body)
        var bodies: [Substring] = []
        for initializer in body.matches(of: /\binit[?!]?\s*[(<]/) where memberLevel.contains(initializer.range.lowerBound) {
            // `Foo.init(…)` in a default value calls one; it declares none.
            if initializer.range.lowerBound > body.startIndex, body[body.index(before: initializer.range.lowerBound)] == "." {
                continue
            }
            guard let parameterList = firstCodeIndex(of: "(", in: body, from: initializer.range.lowerBound) else { continue }
            let afterParameters = try indexAfterGroup(in: body, from: parameterList, what: "init of \(typeName)")
            guard let openingBrace = firstCodeIndex(of: "{", in: body, from: afterParameters) else { continue }
            bodies.append(try groupContents(in: body, from: openingBrace, what: "init of \(typeName)"))
        }
        return bodies
    }

    /// The default value of every stored property `typeName` declares in
    /// `source`, each from after its `=` to the end of the declaration: what
    /// runs whenever the type is made, like its initializer. `static` and
    /// `lazy` properties are left out, since making the type does not run
    /// theirs, and so are computed properties, which have none.
    static func storedPropertyDefaultValues(ofType typeName: String, in source: String) throws -> [Substring] {
        let body = String(try typeBody(named: typeName, in: source))
        let memberLevel = memberLevelIndices(of: body)
        var defaultValues: [Substring] = []
        for declaration in body.matches(of: /\b(?:var|let)\s+\w+\s*(?::[^=\n{]+)?=(?!=)/) where memberLevel.contains(declaration.range.lowerBound) {
            let lineStart = body[..<declaration.range.lowerBound].lastIndex(of: "\n").map { body.index(after: $0) } ?? body.startIndex
            let modifiers = body[lineStart ..< declaration.range.lowerBound]
            guard modifiers.firstMatch(of: /\b(?:static|class|lazy)\b/) == nil else { continue }
            defaultValues.append(declarationEnd(in: body, from: declaration.range.upperBound))
        }
        return defaultValues
    }

    /// The expression starting at `start`: up to the first line break in code
    /// outside every bracket, or past it while the next line goes on with a
    /// `.`.
    private static func declarationEnd(in source: String, from start: String.Index) -> Substring {
        var depth = 0
        var end = source.endIndex
        scan(source, from: start) { index, character, kind in
            guard kind == .code else { return true }
            switch character {
            case "{", "(", "[":
                depth += 1
            case "}", ")", "]":
                guard depth > 0 else {
                    end = index
                    return false
                }
                depth -= 1
            case "\n" where depth == 0:
                let nextLine = source[source.index(after: index)...].drop { $0.isWhitespace }
                guard nextLine.hasPrefix(".") else {
                    end = index
                    return false
                }
            default:
                break
            }
            return true
        }
        return source[start ..< end]
    }

    // MARK: - Views

    /// A view expression in a page: a call such as `Toggle(isOn: …) { … }`
    /// and the modifiers chained on it.
    struct ViewExpression {
        /// The whole expression, from the call to its last modifier.
        let text: Substring
        /// The bodies of the call's trailing closures, without their braces:
        /// the first one, then labelled ones (`} label: { … }`).
        let trailingClosures: [Substring]
        /// Each modifier chained on the view, with its arguments and closures
        /// (`.disabled(…)`, `.background { … }`), in order. A modifier inside
        /// a trailing closure is on a view in that closure, not on this one,
        /// so it is not among them.
        let modifiers: [Substring]

        /// The modifiers named `name` (`onSubmit`, without the dot).
        func modifiers(named name: String) -> [Substring] {
            modifiers.filter { modifier in
                modifier.hasPrefix("." + name) && !(modifier.dropFirst(name.count + 1).first.map(isIdentifierCharacter) ?? false)
            }
        }
    }

    /// The view expression that starts with the first `start` in `source`.
    /// `start` may include the call's opening parenthesis or brace.
    static func viewExpression(startingWith start: String, in source: String) throws -> ViewExpression {
        guard let startRange = source.range(of: start) else {
            throw NotFound(what: "expression starting with \(start)")
        }
        var index = startRange.upperBound
        var trailingClosures: [Substring] = []
        if start.hasSuffix("(") {
            index = try indexAfterGroup(in: source, from: source.index(before: index), what: start)
        } else if start.hasSuffix("{") {
            let openingBrace = source.index(before: index)
            trailingClosures.append(try groupContents(in: source, from: openingBrace, what: start))
            index = try indexAfterGroup(in: source, from: openingBrace, what: start)
        }
        return try viewExpression(in: source, from: startRange.lowerBound, afterCallStart: index, trailingClosures: trailingClosures)
    }

    /// The view expression whose call's name starts at `start`.
    static func viewExpression(at start: String.Index, in source: String) throws -> ViewExpression {
        var index = start
        while index < source.endIndex, isIdentifierCharacter(source[index]) {
            index = source.index(after: index)
        }
        return try viewExpression(in: source, from: start, afterCallStart: index, trailingClosures: [])
    }

    private static func viewExpression(
        in source: String,
        from start: String.Index,
        afterCallStart: String.Index,
        trailingClosures initialTrailingClosures: [Substring]
    ) throws -> ViewExpression {
        var trailingClosures = initialTrailingClosures
        var index = try callRemainderEnd(in: source, from: afterCallStart, allowsArguments: initialTrailingClosures.isEmpty, closures: &trailingClosures)
        var modifiers: [Substring] = []
        while let modifierNameEnd = modifierNameEnd(in: source, from: index) {
            let modifierStart = source[index...].firstIndex { !$0.isWhitespace } ?? index
            var modifierClosures: [Substring] = []
            index = try callRemainderEnd(in: source, from: modifierNameEnd, allowsArguments: true, closures: &modifierClosures)
            modifiers.append(source[modifierStart ..< index])
        }
        return ViewExpression(text: source[start ..< index], trailingClosures: trailingClosures, modifiers: modifiers)
    }

    /// The modifiers chained on every view around `position`: for each
    /// closure that `position` is in, the modifiers on the call the closure
    /// belongs to (`Section { … }.onSubmit { … }`), innermost first.
    static func modifiersOnEnclosingViews(of position: String.Index, in source: String) throws -> [Substring] {
        var openingBraces: [String.Index] = []
        scan(source, from: source.startIndex) { index, character, kind in
            guard index < position else { return false }
            guard kind == .code else { return true }
            if character == "{" {
                openingBraces.append(index)
            } else if character == "}" {
                openingBraces.removeLast()
            }
            return true
        }
        var modifiers: [Substring] = []
        for openingBrace in openingBraces.reversed() {
            // The closure itself, so labelled closures after it are skipped.
            var closures = [try groupContents(in: source, from: openingBrace, what: "closure")]
            var index = try indexAfterGroup(in: source, from: openingBrace, what: "closure")
            index = try callRemainderEnd(in: source, from: index, allowsArguments: false, closures: &closures)
            while let modifierNameEnd = modifierNameEnd(in: source, from: index) {
                let modifierStart = source[index...].firstIndex { !$0.isWhitespace } ?? index
                var modifierClosures: [Substring] = []
                index = try callRemainderEnd(in: source, from: modifierNameEnd, allowsArguments: true, closures: &modifierClosures)
                modifiers.append(source[modifierStart ..< index])
            }
        }
        return modifiers
    }

    /// The end of the rest of a call from `start`: its argument list, when
    /// `allowsArguments` and one is there, then its trailing closures —
    /// `{ … }`, and labelled ones such as `label: { … }` — whose bodies go
    /// into `closures`.
    private static func callRemainderEnd(
        in source: String,
        from start: String.Index,
        allowsArguments: Bool,
        closures: inout [Substring]
    ) throws -> String.Index {
        var index = start
        var allowsArguments = allowsArguments
        while true {
            guard let next = source[index...].firstIndex(where: { !$0.isWhitespace }) else { return index }
            if source[next] == "(", allowsArguments {
                index = try indexAfterGroup(in: source, from: next, what: "argument list")
                allowsArguments = false
            } else if source[next] == "{" {
                closures.append(try groupContents(in: source, from: next, what: "trailing closure"))
                index = try indexAfterGroup(in: source, from: next, what: "trailing closure")
                allowsArguments = false
            } else if !closures.isEmpty, let openingBrace = labelledClosureBrace(in: source, from: next) {
                closures.append(try groupContents(in: source, from: openingBrace, what: "labelled trailing closure"))
                index = try indexAfterGroup(in: source, from: openingBrace, what: "labelled trailing closure")
            } else {
                return index
            }
        }
    }

    /// The opening brace of a labelled trailing closure (`label: {`) that
    /// starts at `start`, if one does.
    private static func labelledClosureBrace(in source: String, from start: String.Index) -> String.Index? {
        var index = start
        while index < source.endIndex, isIdentifierCharacter(source[index]) {
            index = source.index(after: index)
        }
        guard index > start, index < source.endIndex, source[index] == ":" else { return nil }
        let brace = source[source.index(after: index)...].firstIndex { !$0.isWhitespace }
        guard let brace, source[brace] == "{" else { return nil }
        return brace
    }

    /// The end of a modifier's name when the next code after `start` is a
    /// modifier (`.name`).
    private static func modifierNameEnd(in source: String, from start: String.Index) -> String.Index? {
        guard let dot = source[start...].firstIndex(where: { !$0.isWhitespace }), source[dot] == "." else { return nil }
        var index = source.index(after: dot)
        while index < source.endIndex, isIdentifierCharacter(source[index]) {
            index = source.index(after: index)
        }
        return index > source.index(after: dot) ? index : nil
    }

    private static func isIdentifierCharacter(_ character: Character) -> Bool {
        character.isLetter || character.isNumber || character == "_"
    }

    /// The text inside the braces that `start`, ending in `{`, opens at its
    /// first occurrence in `source`: a closure's body without what follows it.
    static func closureBody(startingWith start: String, in source: String) throws -> Substring {
        guard start.hasSuffix("{"), let startRange = source.range(of: start) else {
            throw NotFound(what: "closure starting with \(start)")
        }
        return try groupContents(in: source, from: source.index(before: startRange.upperBound), what: start)
    }
}
