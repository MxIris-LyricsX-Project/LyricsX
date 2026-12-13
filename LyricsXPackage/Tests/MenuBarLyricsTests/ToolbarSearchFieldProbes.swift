import LyricsXFoundation
import Testing
import StatusItemProbeSupport

/// The Search Lyrics panel's stacked layout puts its two search fields in the
/// toolbar. Each field shows its own symbol — a note for the title, a person
/// for the artist — where the magnifying glass usually goes, as it does in
/// the split layout's sidebar; and from macOS 26 each gets the border
/// `LyricsSearchPanelSearchFieldBorder` picks, since the toolbar draws none
/// around a field off its glass.
///
/// The fields sit in the toolbar of a real window set up like the panel's,
/// inside the probe host: what the toolbar does to a field only happens once
/// the field is in one (~1 s each; a window flashes on screen).
@Suite(.serialized)
struct ToolbarSearchFieldProbes {
    /// Red on the old fields: the toolbar makes them large, and a search
    /// field puts the magnifying glass back when its control size changes.
    @Test(arguments: LyricsSearchPanelSearchFieldBorder.allCases)
    func searchFieldsKeepTheirSymbolsInTheToolbar(border: LyricsSearchPanelSearchFieldBorder) async throws {
        let report = try await run(border: border)
        for field in report.fields {
            #expect(
                field.keepsGivenSearchButtonImage,
                "The \(field.placeholder) field shows \(field.searchButtonImageDescription ?? "no image") (control size \(field.controlSize))"
            )
        }
    }

    @Test func glassHoldsEachFieldInASearchItem() async throws {
        let report = try await run(border: .glass)
        for field in report.fields {
            #expect(field.itemIsSearchItem == Self.systemHasGlass, "The \(field.placeholder) field's item")
            #expect(field.outlineWidth == 0, "The \(field.placeholder) field draws an outline as well")
        }
    }

    @Test func outlineDrawsAroundEachFieldOffTheGlass() async throws {
        let report = try await run(border: .outline)
        for field in report.fields {
            #expect(!field.itemIsSearchItem, "The \(field.placeholder) field is on the glass as well")
            #expect((field.outlineWidth > 0) == Self.systemHasGlass, "The \(field.placeholder) field's outline is \(field.outlineWidth) wide")
        }
    }

    private static var systemHasGlass: Bool {
        if #available(macOS 26, *) { true } else { false }
    }

    private func run(border: LyricsSearchPanelSearchFieldBorder) async throws -> ToolbarSearchFieldReport {
        let report = try await StatusItemProbeHostLauncher.run(as: ToolbarSearchFieldReport.self) { reportPath in
            .toolbarSearchFields(border: border.rawValue, reportPath: reportPath)
        }
        try #require(report.problem == nil, "The probe could not look: \(report.problem ?? "")")
        try #require(report.border == border.rawValue)
        return report
    }
}
