import Foundation

extension LyricsPreviewDocument {
    /// The whole page, for a `QLPreviewReply` of type `.html`.
    public var html: String {
        let paragraphs = lines.map { "<p>\(Self.escaped($0.text))</p>" }.joined(separator: "\n")
        return """
        <!DOCTYPE html>
        <html>
        <head><meta charset="utf-8"></head>
        <body>
        <h1>\(Self.escaped(title))</h1>
        \(paragraphs)
        </body>
        </html>
        """
    }

    /// `text` with every character HTML gives a meaning written as itself.
    private static func escaped(_ text: String) -> String {
        text.reduce(into: "") { result, character in
            switch character {
            case "&": result += "&amp;"
            case "<": result += "&lt;"
            case ">": result += "&gt;"
            case "\"": result += "&quot;"
            case "'": result += "&#39;"
            default: result.append(character)
            }
        }
    }
}
