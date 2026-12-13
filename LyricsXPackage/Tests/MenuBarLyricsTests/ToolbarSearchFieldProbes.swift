import LyricsXFoundation
import Testing
import StatusItemProbeSupport

/// The Search Lyrics panel's stacked layout puts its two search fields in the
/// toolbar. Each field shows its own symbol — a note for the title, a person
/// for the artist — where the magnifying glass usually goes, as it does in
/// the split layout's sidebar; and from macOS 26 each sits in a search item,
/// on the toolbar's glass, since the toolbar draws nothing around a field in
/// a plain view item.
///
/// The fields sit in the toolbar of a real window set up like the panel's,
/// inside the probe host: what the toolbar does to a field only happens once
/// the field is in one (~1 s each; a window flashes on screen).
@Suite(.serialized)
struct ToolbarSearchFieldProbes {
    /// Red on the old fields: the toolbar makes them large, and a search
    /// field puts the magnifying glass back when its control size changes.
    @Test func searchFieldsKeepTheirSymbolsInTheToolbar() async throws {
        let report = try await run()
        for field in report.fields {
            #expect(
                field.keepsGivenSearchButtonImage,
                "The \(field.placeholder) field shows \(field.searchButtonImageDescription ?? "no image") (control size \(field.controlSize))"
            )
        }
    }

    @Test func eachFieldSitsInASearchItemFromMacOS26() async throws {
        let report = try await run()
        for field in report.fields {
            #expect(field.itemIsSearchItem == Self.systemHasGlass, "The \(field.placeholder) field's item")
        }
    }

    private static var systemHasGlass: Bool {
        if #available(macOS 26, *) { true } else { false }
    }

    private func run() async throws -> ToolbarSearchFieldReport {
        let report = try await StatusItemProbeHostLauncher.run(as: ToolbarSearchFieldReport.self) { reportPath in
            .toolbarSearchFields(reportPath: reportPath)
        }
        try #require(report.problem == nil, "The probe could not look: \(report.problem ?? "")")
        return report
    }
}
