import LyricsAppCore
import LyricsSettings
import SwiftUI

/// The menu of languages the app can show its interface in, after
/// Automatic; a change takes effect at the next launch.
///
/// The choice lives in `UserDefaults` as `SelectedLanguage` beside
/// `AppleLanguages`, which nothing observes, so the menu keeps its own copy
/// and writes both on each change (`InterfaceLanguagePolicy`, tested in
/// `LyricsSettingsTests`). The label is the layout's, as a `Picker`'s.
struct InterfaceLanguagePicker<Label: View>: View {
    /// The languages the menu offers, after Automatic.
    private static var interfaceLanguageIdentifiers: [String] {
        interfaceLanguagePickerLanguageIdentifiers
    }

    private let label: Label

    /// The menu's selection; `nil` is Automatic.
    @State
    private var interfaceLanguageIdentifier = InterfaceLanguagePolicy.selectedLanguageIdentifier(
        storedSelectedLanguage: defaults[.selectedLanguage],
        among: Self.interfaceLanguageIdentifiers
    )

    init(@ViewBuilder label: () -> Label) {
        self.label = label()
    }

    var body: some View {
        Picker(selection: $interfaceLanguageIdentifier) {
            Text("Auto").tag(String?.none)
            Divider()
            ForEach(Self.interfaceLanguageIdentifiers, id: \.self) { languageIdentifier in
                Text(verbatim: InterfaceLanguagePolicy.displayName(for: languageIdentifier))
                    .tag(String?.some(languageIdentifier))
            }
        } label: {
            label
        }
        .onChange(of: interfaceLanguageIdentifier) { _, languageIdentifier in
            storeInterfaceLanguage(languageIdentifier)
        }
    }

    private func storeInterfaceLanguage(_ languageIdentifier: String?) {
        let storedLanguages = InterfaceLanguagePolicy.storedLanguages(forLanguageIdentifier: languageIdentifier)
        if let selectedLanguage = storedLanguages.selectedLanguage {
            defaults[.selectedLanguage] = selectedLanguage
        } else {
            defaults.remove(.selectedLanguage)
        }
        if let appleLanguages = storedLanguages.appleLanguages {
            defaults[.appleLanguages] = appleLanguages
        } else {
            defaults.remove(.appleLanguages)
        }
    }
}

/// The languages `InterfaceLanguagePicker` offers, worked out once: a generic
/// type cannot have a stored static property.
private let interfaceLanguagePickerLanguageIdentifiers = InterfaceLanguagePolicy.languageIdentifiers(
    fromLocalizations: Bundle.main.localizations
)
