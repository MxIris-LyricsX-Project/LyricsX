import AppKit
import LyricsSettings
import MusicPlayer

extension MusicPlayerName {
    var icon: NSImage {
        switch self {
        case .appleMusic: return #imageLiteral(resourceName: "iTunes_icon")
        case .spotify: return #imageLiteral(resourceName: "spotify_icon")
        case .vox: return #imageLiteral(resourceName: "vox_icon")
        case .audirvana: return #imageLiteral(resourceName: "audirvana_icon")
        case .swinsian: return #imageLiteral(resourceName: "swinsian_icon")
        }
    }

    /// The player's name as the settings show it beside its icon: Music is
    /// still "iTunes" there, as in the old window, and none is translated.
    var preferredPlayerTitle: String {
        switch self {
        case .appleMusic: "iTunes"
        case .spotify: "Spotify"
        case .vox: "Vox"
        case .audirvana: "Audirvana"
        case .swinsian: "Swinsian"
        }
    }
}

extension NSFont {
    convenience init?(name fontName: String, size fontSize: CGFloat, fallback fallbackNames: [String]) {
        let cascadeList = fallbackNames.compactMap {
            NSFontDescriptor(name: $0, size: fontSize)
                .matchingFontDescriptor(withMandatoryKeys: [.name, .size])
        }
        let descriptor = NSFontDescriptor(fontAttributes: [.name: fontName, .cascadeList: cascadeList])
        self.init(descriptor: descriptor, size: fontSize)
    }
}

extension Settings.DesktopLyrics {
    var desktopLyricsFont: NSFont {
        NSFont(
            name: desktopLyricsFontName,
            size: CGFloat(desktopLyricsFontSize),
            fallback: desktopLyricsFontNameFallback
        )
            ?? NSFont.systemFont(ofSize: CGFloat(desktopLyricsFontSize))
    }
}

extension NSImage {
    func scaled(to size: NSSize) -> NSImage {
        NSImage(size: size, flipped: false) { rect in
            let srcRect = NSRect(origin: .zero, size: self.size)
            self.draw(in: rect, from: srcRect, operation: .copy, fraction: 1)
            return true
        }
    }
}
