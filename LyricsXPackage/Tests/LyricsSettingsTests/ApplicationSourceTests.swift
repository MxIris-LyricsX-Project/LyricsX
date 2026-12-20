import Foundation
import Testing

// The source guards are only as good as `ApplicationSource`'s reading of
// Swift: a brace in a comment or a string ending a function early, a function
// found by a prefix of its name, or a modifier on a label counted as one on
// the view would let a guard pass on wiring that is not there.

@Test
func swiftFilesAreReadWithoutTheirComments() throws {
    let source = try ApplicationSource.text(of: "LyricsX/Settings/LyricsXSettingsWindowController.swift")
    #expect(source.firstMatch(of: /(?m)^\s*\/\/\//) == nil, "the window controller's documentation comments are still there")
    #expect(source.contains("final class LyricsXSettingsWindowController"))
}

@Test
func otherFilesAreReadAsTheyAre() throws {
    let storyboard = try ApplicationSource.text(of: "LyricsX/Supporting Files/Base.lproj/Main.storyboard")
    #expect(storyboard.hasPrefix("<?xml"))
}

@Test
func commentsAreLeftOutAndStringLiteralsKept() {
    let source = #"""
    let url = "https://example.com" // a comment
    /* a block /* nested */ comment */ let raw = #"// not a comment"#
    """#
    let withoutComments = ApplicationSource.removingComments(from: source)
    #expect(withoutComments.contains(#""https://example.com""#))
    #expect(withoutComments.contains(##"#"// not a comment"#"##))
    #expect(!withoutComments.contains("a comment\n"))
    #expect(!withoutComments.contains("nested"))
}

@Test
func aFunctionBodyIgnoresBracesInCommentsAndStrings() throws {
    let source = #"""
    func storePendingEdits() {
        let closing = "}"
        let interpolated = "\(values.map { "}\($0)" })"
        let raw = #"}"#
        /* } */
        // }
        store()
    }
    func other() {}
    """#
    let body = try ApplicationSource.functionBody(named: "storePendingEdits", in: source)
    #expect(body.contains("store()"), "the body ended at a brace in a comment or a string: \(body)")
    #expect(!body.contains("func other"))
}

@Test
func aFunctionIsFoundByItsWholeName() throws {
    let source = """
    func updateLyricsManagerLater() { later() }
    func updateLyricsManager<Element>(_ element: Element) { now() }
    """
    let body = try ApplicationSource.functionBody(named: "updateLyricsManager", in: source)
    #expect(body.contains("now()"), "found \(body)")
    #expect(throws: ApplicationSource.NotFound.self) {
        try ApplicationSource.functionBody(named: "updateLyrics", in: source)
    }
}

@Test
func aViewsModifiersLeaveOutItsLabel() throws {
    let source = """
    Button {
        run()
    } label: {
        Text("Run")
            .disabled(isRunning)
    }
    .help("Runs it")
    Toggle(isOn: $isOn) {
        Text("On")
            .disabled(true)
    }
    .labelsHidden()
    """
    let button = try ApplicationSource.viewExpression(startingWith: "Button {", in: source)
    #expect(button.trailingClosures.count == 2, "\(button.trailingClosures)")
    #expect(button.trailingClosures.last?.contains(".disabled(isRunning)") == true)
    #expect(button.modifiers == [#".help("Runs it")"#])
    #expect(button.modifiers(named: "disabled").isEmpty)

    let toggle = try ApplicationSource.viewExpression(startingWith: "Toggle(isOn: $isOn)", in: source)
    #expect(toggle.modifiers == [".labelsHidden()"])
}

@Test
func modifiersOnEnclosingViewsReachAFieldInside() throws {
    let source = """
    var body: some View {
        SettingsForm {
            Section {
                TextField("Name", text: $name)
            }
            .onSubmit { storeName() }
        }
        .onDisappear(perform: storePendingEdits)
    }
    """
    let field = try #require(source.range(of: "TextField(")).lowerBound
    let modifiers = try ApplicationSource.modifiersOnEnclosingViews(of: field, in: source)
    #expect(modifiers == [".onSubmit { storeName() }", ".onDisappear(perform: storePendingEdits)"])
}

@Test
func everyInitializerAndDefaultValueOfATypeIsFound() throws {
    let source = """
    final class Model {
        struct Row {
            let name = Nested.make()
            init(name: String) { nestedInit() }
        }
        private let controller = Controller.shared
        static let shared = Model()
        lazy var later = Later()
        var computed: Int { compute() }
        private(set) var rows: [Row] = Row
            .all()
        init?(failable: Int) { failableInit() }
        convenience init() { self.init(failable: 0)! }
        func load() { let local = Local() }
    }
    """
    let initializers = try ApplicationSource.initializerBodies(ofType: "Model", in: source)
    #expect(initializers.map { $0.trimmingCharacters(in: .whitespaces) } == ["failableInit()", "self.init(failable: 0)!"])
    let defaultValues = try ApplicationSource.storedPropertyDefaultValues(ofType: "Model", in: source)
    #expect(defaultValues.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) } == ["Controller.shared", "Row\n        .all()"])
}
