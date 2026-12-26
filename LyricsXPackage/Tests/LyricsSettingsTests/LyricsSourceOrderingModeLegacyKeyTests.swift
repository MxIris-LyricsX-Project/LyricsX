import Foundation
import LyricsFoundation
import Testing

// The ordering mode replaced the old `LyricsSourcePriorityEnabled` checkbox,
// which a build from before the modes still reads. Two pieces of the app keep
// the two in step, and both live in the app target, so these read their
// source: the Lyrics Sources page writes the checkbox's nearest equivalent
// (`LyricsSourceOrderingMode.legacySourcePriorityEnabled`, tested in
// `LyricsSourceListTests`) with every mode it stores, and `UserDefaultsMigrator`
// seeds the mode from the checkbox once, as the mode that writes that state.

@Test
func choosingAnOrderingModeWritesTheLegacyKey() throws {
    let source = try ApplicationSource.text(of: "LyricsX/Settings/Controls/LyricsSourceOrderingModePicker.swift")

    #expect(source.contains("Picker(selection: orderingModeSelection)"), "the ordering mode picker does not go through orderingModeSelection")
    let selection = #/private var orderingModeSelection: Binding<LyricsSourceOrderingMode> \{\s*Binding \{\s*orderingMode\s*\} set: \{ (\w+) in\s*lyricsSources\.lyricsSourceOrderingMode = (\w+)\.rawValue\s*defaults\[\.lyricsSourcePriorityEnabled\] = (\w+)\.legacySourcePriorityEnabled\s*\}/#
    let match = try #require(source.firstMatch(of: selection), "choosing a mode does not store it and the legacy checkbox together")
    #expect(match.output.1 == match.output.2 && match.output.1 == match.output.3, "the mode stored and the checkbox written come from different values")
}

@Test
func theModeSeededFromTheLegacyKeyWritesItBack() throws {
    let source = try ApplicationSource.text(of: "LyricsXPackage/Sources/LyricsAppCore/Services/UserDefaultsMigrator.swift")
    let seeding = try ApplicationSource.functionBody(named: "migrateSourceOrderingModeIfNeeded", in: source)

    #expect(seeding.contains("let legacyKey = UserDefaults.DefaultsKeys.lyricsSourcePriorityEnabled.key"), "the seeding does not read the legacy checkbox")
    let rule = #/let (\w+) = userDefaults\.bool\(forKey: legacyKey\)\s*let mode: LyricsSourceOrderingMode = (\w+) \? \.(\w+) : \.(\w+)\s*userDefaults\.set\(mode\.rawValue, forKey: orderingModeKey\)/#
    let match = try #require(seeding.firstMatch(of: rule), "the seeding rule is not a choice between two modes on the checkbox")
    #expect(match.output.1 == match.output.2, "the mode is not chosen on the checkbox's value")

    func mode(named name: Substring) throws -> LyricsSourceOrderingMode {
        try #require(LyricsSourceOrderingMode.allCases.first { "\($0)" == name }, "no ordering mode named \(name)")
    }
    // Each state of the checkbox seeds a mode that writes that same state
    // back, so seeding and then saving leaves a downgraded build where it was.
    let modeSeededFromChecked = try mode(named: match.output.3)
    let modeSeededFromUnchecked = try mode(named: match.output.4)
    #expect(modeSeededFromChecked.legacySourcePriorityEnabled == true, "a checked box seeds \(modeSeededFromChecked)")
    #expect(modeSeededFromUnchecked.legacySourcePriorityEnabled == false, "an unchecked box seeds \(modeSeededFromUnchecked)")
}
