import Foundation

/// What choosing an interface language writes into the app's own
/// `UserDefaults` domain.
public struct InterfaceLanguageDefaults: Equatable, Sendable {
    /// `SelectedLanguage`, the choice the menu shows again; `nil` removes it.
    public var selectedLanguage: String?
    /// `AppleLanguages`, which AppKit reads at launch to pick the app's
    /// localization; `nil` removes it, so the system's language order applies.
    public var appleLanguages: [String]?

    public init(selectedLanguage: String?, appleLanguages: [String]?) {
        self.selectedLanguage = selectedLanguage
        self.appleLanguages = appleLanguages
    }
}

/// The General page's interface language menu: Automatic, then each language
/// the app is localized into, named in that language.
///
/// The choice lives in `UserDefaults`, not in ``Settings``: `AppleLanguages`
/// is the system's key, read before the app runs any code, and
/// `SelectedLanguage` is kept beside it. A new language takes effect at the
/// next launch.
public enum InterfaceLanguagePolicy {
    /// The languages the menu offers: the bundle's localizations, without
    /// `Base`, in identifier order.
    public static func languageIdentifiers(fromLocalizations localizations: [String]) -> [String] {
        localizations
            .filter { !$0.localizedCaseInsensitiveContains("Base") }
            .sorted()
    }

    /// The menu's selection: the stored choice while the menu offers it,
    /// Automatic (`nil`) otherwise.
    public static func selectedLanguageIdentifier(
        storedSelectedLanguage: String?,
        among languageIdentifiers: [String]
    ) -> String? {
        guard let storedSelectedLanguage, languageIdentifiers.contains(storedSelectedLanguage) else {
            return nil
        }
        return storedSelectedLanguage
    }

    /// What choosing `languageIdentifier` writes; `nil` is Automatic, which
    /// removes both keys.
    public static func storedLanguages(forLanguageIdentifier languageIdentifier: String?) -> InterfaceLanguageDefaults {
        guard let languageIdentifier else {
            return InterfaceLanguageDefaults(selectedLanguage: nil, appleLanguages: nil)
        }
        return InterfaceLanguageDefaults(selectedLanguage: languageIdentifier, appleLanguages: [languageIdentifier])
    }

    /// The language's name in itself: the script's name for an identifier
    /// with one (`zh-Hans` is 简体中文), the language's otherwise, and the
    /// identifier itself when Foundation has no name for it.
    public static func displayName(for languageIdentifier: String) -> String {
        let locale = Locale(identifier: languageIdentifier)
        let components = languageIdentifier.split(separator: "-", maxSplits: 1)
        let name = if components.count == 2 {
            locale.localizedString(forScriptCode: String(components[1]))
        } else {
            locale.localizedString(forLanguageCode: languageIdentifier)
        }
        return name ?? languageIdentifier
    }
}
