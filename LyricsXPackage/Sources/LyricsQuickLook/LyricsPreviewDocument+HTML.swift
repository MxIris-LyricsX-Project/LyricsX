import Foundation

extension LyricsPreviewDocument {
    /// The whole page, for a `QLPreviewReply` of type `.html`. It refers to
    /// nothing outside itself, and is well-formed XML too, which is how the
    /// tests read it.
    public var html: String {
        let isTimed = lines.contains { $0.timestamp != nil }
        return """
        <!DOCTYPE html>
        <html>
        <head>
        <meta charset="utf-8"/>
        <title>\(Self.escaped(title))</title>
        <style>
        \(Self.styleSheet)
        </style>
        </head>
        <body>
        <header>
        \(headerHTML)
        </header>
        <main class="\(isTimed ? "timed" : "untimed")">
        \(lines.map(Self.html(for:)).joined(separator: "\n"))
        </main>
        </body>
        </html>
        """
    }

    private var headerHTML: String {
        let heading = Self.element("h1", text: title)
        let credits = [artist, album].compactMap(\.self).joined(separator: " — ")
        return credits.isEmpty ? heading : heading + Self.element("p", text: credits)
    }

    private static func html(for line: Line) -> String {
        guard !line.isGap else { return #"<div class="gap"></div>"# }
        let timestamp = line.timestamp.map { "<time>\(escaped($0))</time>" } ?? ""
        let translation = line.translation.map { element("p", class: "translation", text: $0) } ?? ""
        return #"<div class="line">"# + timestamp + element("p", text: line.text) + translation + "</div>"
    }

    /// An element holding text from the file. `dir="auto"` lets each one run
    /// the way its own language is written.
    private static func element(_ name: String, class className: String? = nil, text: String) -> String {
        let classAttribute = className.map { #" class="\#($0)""# } ?? ""
        return #"<\#(name)\#(classAttribute) dir="auto">\#(escaped(text))</\#(name)>"#
    }

    /// `text` with every character HTML gives a meaning written as itself, and
    /// without the control characters that no page may hold.
    private static func escaped(_ text: String) -> String {
        text.unicodeScalars.reduce(into: "") { result, scalar in
            switch scalar {
            case "&": result += "&amp;"
            case "<": result += "&lt;"
            case ">": result += "&gt;"
            case "\"": result += "&quot;"
            case "'": result += "&#39;"
            case "\u{0}" ... "\u{8}",
                 "\u{B}",
                 "\u{C}",
                 "\u{E}" ... "\u{1F}",
                 "\u{FFFE}",
                 "\u{FFFF}": break
            default: result.unicodeScalars.append(scalar)
            }
        }
    }

    /// Only system colours, so the page follows the light and dark appearance.
    /// Times cannot be selected: a selection copies the lyrics alone.
    private static let styleSheet = """
    :root { color-scheme: light dark; }
    body {
        margin: 0;
        padding: 28px 32px 40px;
        font: 15px/1.45 -apple-system, system-ui, sans-serif;
        color: CanvasText;
        background: Canvas;
        overflow-wrap: anywhere;
    }
    header {
        margin-bottom: 20px;
        padding-bottom: 16px;
        border-bottom: 1px solid color-mix(in srgb, CanvasText 14%, transparent);
    }
    h1 { margin: 0; font-size: 22px; font-weight: 700; line-height: 1.25; }
    header p { margin: 4px 0 0; color: color-mix(in srgb, CanvasText 60%, transparent); }
    .line { margin-bottom: 9px; }
    .timed .line { display: grid; grid-template-columns: 54px 1fr; }
    .timed .line p { grid-column: 2; }
    .line p { margin: 0; font-weight: 500; }
    .line .translation {
        font-size: 13px;
        font-weight: 400;
        color: color-mix(in srgb, CanvasText 60%, transparent);
    }
    time {
        font-size: 12px;
        line-height: 21.75px;
        font-variant-numeric: tabular-nums;
        color: color-mix(in srgb, CanvasText 45%, transparent);
        -webkit-user-select: none;
        user-select: none;
    }
    .gap { height: 14px; }
    """
}
