import Foundation

/// What a language field on the Translation page holds once edited.
public enum LanguageTagEntry: Equatable, Sendable {
    /// Nothing typed: the field's default applies.
    case blank
    /// A language tag, in its normalized spelling.
    case languageTag(String)
    /// Not a language tag: the field keeps the stored value.
    case invalid
}

/// The Translation page's check of a typed language tag such as `zh-Hans`
/// or `ja`.
///
/// This is a copy of `AILyricsTranslationPolicy.normalizedLanguageIdentifier`
/// in `LyricsXFoundation`, which the translators read the stored tag back
/// through; the settings module does not depend on that module (and through
/// it on LyricsKit and MusicPlayer). `theLanguageTagRuleMatchesTheTranslators`
/// keeps the two the same.
public enum LanguageTagPolicy {
    public static func entry(for text: String) -> LanguageTagEntry {
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .blank
        }
        return normalizedLanguageTag(text).map(LanguageTagEntry.languageTag) ?? .invalid
    }

    /// `text` as a language tag: a 2–8 letter language subtag and 1–8
    /// character alphanumeric subtags, separated by hyphens or underscores.
    /// The language is lowercased, a 4-letter script capitalized, a 2-letter
    /// or 3-digit region uppercased, anything else lowercased. `nil` when
    /// `text` is not one.
    public static func normalizedLanguageTag(_ text: String) -> String? {
        let languageTag = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "_", with: "-")
        let subtags = languageTag.split(separator: "-", omittingEmptySubsequences: false).map(String.init)
        guard let primaryLanguage = subtags.first,
              (2 ... 8).contains(primaryLanguage.count),
              primaryLanguage.unicodeScalars.allSatisfy(isASCIILetter),
              subtags.dropFirst().allSatisfy({ subtag in
                  (1 ... 8).contains(subtag.count) && subtag.unicodeScalars.allSatisfy(isASCIIAlphanumeric)
              }) else {
            return nil
        }

        return subtags.enumerated().map { index, subtag in
            if index == 0 {
                return subtag.lowercased()
            }
            if subtag.count == 4, subtag.unicodeScalars.allSatisfy(isASCIILetter) {
                return subtag.prefix(1).uppercased() + subtag.dropFirst().lowercased()
            }
            if (subtag.count == 2 && subtag.unicodeScalars.allSatisfy(isASCIILetter)) ||
                (subtag.count == 3 && subtag.unicodeScalars.allSatisfy(isASCIIDigit)) {
                return subtag.uppercased()
            }
            return subtag.lowercased()
        }.joined(separator: "-")
    }

    private static func isASCIILetter(_ scalar: Unicode.Scalar) -> Bool {
        ("a" ... "z").contains(scalar) || ("A" ... "Z").contains(scalar)
    }

    private static func isASCIIDigit(_ scalar: Unicode.Scalar) -> Bool {
        ("0" ... "9").contains(scalar)
    }

    private static func isASCIIAlphanumeric(_ scalar: Unicode.Scalar) -> Bool {
        isASCIILetter(scalar) || isASCIIDigit(scalar)
    }
}
