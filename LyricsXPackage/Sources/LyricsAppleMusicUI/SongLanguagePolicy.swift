import Foundation
import LyricsKit

extension AppleMusicLyrics {
    /// Which language a song's lyrics are in, for the one thing the panel needs
    /// it for: Music never swells the words of an Arabic, Hebrew, Chinese or
    /// Japanese song (`LyricsLanguageCapabilities`).
    ///
    /// Music reads it from the TTML, and only Apple Music's lyrics carry it here
    /// (the `lang` tag). For every other source it is worked out from the
    /// writing itself, over the whole song as Music has it: one language a song,
    /// so an English phrase in a Chinese song is not swelled either.
    ///
    /// Counting the writing rather than asking for the best-matching language is
    /// deliberate. `CFStringTokenizerCopyBestStringLanguage`, which gives the app
    /// its `metadata.language`, leans on the start of the text: in a sample of
    /// 866 downloaded songs it took one Chinese song in twenty for English
    /// because its first line was the English title.
    enum SongLanguagePolicy {
        static func languageIdentifier(for lyrics: Lyrics) -> String? {
            if let languageTag = lyrics.idTags[.init("lang")], !languageTag.isEmpty {
                return languageTag
            }
            return languageIdentifier(writtenIn: lyrics.lines.lazy.filter(\.enabled).map(\.content))
        }

        /// The writing most of the song uses, or `nil` when that is one Music
        /// swells (or there is none to go by).
        ///
        /// Chinese and Japanese are counted by character and everything else by
        /// word, which is about one sung unit each. Any kana makes such a song
        /// Japanese; a Chinese one that borrows の is called so too, which
        /// changes nothing, because neither is swelled.
        static func languageIdentifier(writtenIn contents: some Sequence<String>) -> String? {
            var hanCount = 0
            var kanaCount = 0
            var arabicWordCount = 0
            var hebrewWordCount = 0
            var otherWordCount = 0
            for content in contents {
                var precedingScript: Script?
                for scalar in content.unicodeScalars {
                    let script = Script(scalar)
                    defer { precedingScript = script }
                    let startsWord = script != precedingScript
                    switch script {
                    case .han: hanCount += 1
                    case .kana: kanaCount += 1
                    case .arabic: arabicWordCount += startsWord ? 1 : 0
                    case .hebrew: hebrewWordCount += startsWord ? 1 : 0
                    case .other: otherWordCount += startsWord ? 1 : 0
                    case nil: break
                    }
                }
            }
            let eastAsianCount = hanCount + kanaCount
            let largestCount = max(eastAsianCount, arabicWordCount, hebrewWordCount, otherWordCount)
            switch largestCount {
            case 0: return nil
            case eastAsianCount: return kanaCount > 0 ? "ja" : "zh"
            case otherWordCount: return nil
            case arabicWordCount: return "ar"
            default: return "he"
            }
        }

        private enum Script {
            case han
            case kana
            case arabic
            case hebrew
            /// Any other letter: Latin, Hangul, Cyrillic, Thai…
            case other

            /// `nil` for anything that is not a letter.
            init?(_ scalar: Unicode.Scalar) {
                switch scalar.value {
                // With the repetition mark 々 and its neighbours.
                case 0x3005 ... 0x3007,
                     0x3400 ... 0x4DBF,
                     0x4E00 ... 0x9FFF,
                     0xF900 ... 0xFAFF,
                     0x20000 ... 0x323AF:
                    self = .han
                // With the long vowel mark ー and the repetition marks.
                case 0x3041 ... 0x3096,
                     0x309D ... 0x309F,
                     0x30A1 ... 0x30FA,
                     0x30FC ... 0x30FF,
                     0x31F0 ... 0x31FF,
                     0xFF66 ... 0xFF9D:
                    self = .kana
                case 0x0600 ... 0x06FF,
                     0x0750 ... 0x077F,
                     0x08A0 ... 0x08FF,
                     0xFB50 ... 0xFDFF,
                     0xFE70 ... 0xFEFC:
                    self = .arabic
                case 0x0591 ... 0x05F4,
                     0xFB1D ... 0xFB4F:
                    self = .hebrew
                default:
                    // An apostrophe keeps "don't" one word.
                    guard scalar.properties.isAlphabetic || scalar == "'" || scalar == "’" else { return nil }
                    self = .other
                }
            }
        }
    }
}
