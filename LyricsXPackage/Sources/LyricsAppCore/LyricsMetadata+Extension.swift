import Foundation
import LyricsFoundation
import LyricsSettings

public extension Lyrics.Metadata.Key {
    static var localURL = Lyrics.Metadata.Key("localURL")
    static var localFileFingerprint = Lyrics.Metadata.Key("localFileFingerprint")
    static var title = Lyrics.Metadata.Key("title")
    static var artist = Lyrics.Metadata.Key("artist")
    static var needsPersist = Lyrics.Metadata.Key("needsPersist")
    static var language = Lyrics.Metadata.Key("language")
}

public extension Lyrics.Metadata {
    var localURL: URL? {
        get { return data[.localURL] as? URL }
        set { data[.localURL] = newValue }
    }

    /// What the file at `localURL` said when these lyrics were read from it or
    /// last saved to it. See `LyricsFileRevisions`.
    internal var localFileFingerprint: String? {
        get { return data[.localFileFingerprint] as? String }
        set { data[.localFileFingerprint] = newValue }
    }

    var title: String? {
        get { return data[.title] as? String }
        set { data[.title] = newValue }
    }

    var artist: String? {
        get { return data[.artist] as? String }
        set { data[.artist] = newValue }
    }

    var needsPersist: Bool {
        get { return data[.needsPersist] as? Bool ?? false }
        set { data[.needsPersist] = newValue }
    }

    var language: String? {
        get { return data[.language] as? String }
        set { data[.language] = newValue }
    }
}

public extension Lyrics {
    /// Which translation language to show when the user has not named one, or
    /// nil when the file carries none.
    var displayTranslationLanguage: String? {
        @Dependency(\.settingsSnapshot) var settingsSnapshot
        guard let preferredLanguage = settingsSnapshot.current.translation.preferredLyricsTranslationLanguage else {
            return bestCoveringTranslationLanguage()
        }
        return metadata.translationLanguages.first {
            AILyricsTranslationPolicy.languageIdentifiersMatch($0, preferredLanguage)
        }
    }

    func displayTranslation(for line: LyricsLine) -> String? {
        @Dependency(\.settingsSnapshot) var settingsSnapshot
        let preferredLanguage = settingsSnapshot.current.translation.preferredLyricsTranslationLanguage
        let language: String?
        if let preferredLanguage {
            guard let matchingLanguage = metadata.translationLanguages.first(where: {
                AILyricsTranslationPolicy.languageIdentifiersMatch($0, preferredLanguage)
            }) else {
                return nil
            }
            language = matchingLanguage
        } else {
            language = bestCoveringTranslationLanguage()
        }

        var candidates = language.map { [Optional.some($0)] } ?? []
        if preferredLanguage == nil {
            if metadata.attachmentTags.contains(where: { $0.rawValue.lowercased() == "tr" }) {
                candidates.append(nil)
            }
        }
        guard !candidates.isEmpty else { return nil }
        return line.attachments.translation(languageCodeCandidate: candidates)
    }
}
