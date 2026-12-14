import AppKit
import LyricsXSettings

class PreferenceDisplayViewController: PreferenceViewController, FontSelectTextFieldDelegate {
    @IBOutlet var karaokeFontSelectField: FontSelectTextField!
    @IBOutlet var hudFontSelectField: FontSelectTextField!

    @IBOutlet var fontFallbackLabel: NSTextField!
    @IBOutlet var removeFontFallbackButton: NSButton!

    @Dependency(\.settings) private var settings

    override func viewDidLoad() {
        karaokeFontSelectField.selectedFont = settings.desktopLyrics.desktopLyricsFont
        karaokeFontSelectField.fontChangeDelegate = self
        hudFontSelectField.selectedFont = settings.lyricsWindow.lyricsWindowFont
        hudFontSelectField.fontChangeDelegate = self
        updateScreenFontFallback()
        super.viewDidLoad()
    }

    func updateScreenFontFallback() {
        guard let fallback = settings.desktopLyrics.desktopLyricsFontNameFallback.first else {
            fontFallbackLabel.isHidden = true
            removeFontFallbackButton.isHidden = true
            return
        }
        fontFallbackLabel.isHidden = false
        removeFontFallbackButton.isHidden = false
        let format = NSLocalizedString("Font Fallback: %@", comment: "")
        fontFallbackLabel.stringValue = String(format: format, arguments: [fallback])
    }

    @IBAction func removeFontFallbackAction(_ sender: Any) {
        settings.desktopLyrics.desktopLyricsFontNameFallback.removeAll()
        updateScreenFontFallback()
    }

    func fontChanged(from oldFont: NSFont, to newFont: NSFont, sender: FontSelectTextField) {
        if sender === karaokeFontSelectField {
            settings.desktopLyrics.desktopLyricsFontName = newFont.fontName
            settings.desktopLyrics.desktopLyricsFontSize = Int(newFont.pointSize)
            if (oldFont.familyName != nil && oldFont.familyName != newFont.familyName)
                || oldFont.fontName != newFont.fontName {
                // guarantee different font family of font fallback
                var fallback = settings.desktopLyrics.desktopLyricsFontNameFallback
                if let index = fallback.firstIndex(of: newFont.fontName) {
                    fallback.remove(at: index)
                }
                fallback.insert(oldFont.fontName, at: 0)
                settings.desktopLyrics.desktopLyricsFontNameFallback = Array(fallback.prefix(fontNameFallbackCountMax))
                updateScreenFontFallback()
            }
        } else if sender === hudFontSelectField {
            settings.lyricsWindow.lyricsWindowFontName = newFont.fontName
            settings.lyricsWindow.lyricsWindowFontSize = Int(newFont.pointSize)
        }
    }
}

class AlphaColorWell: NSColorWell {
    override func activate(_ exclusive: Bool) {
        NSColorPanel.shared.showsAlpha = true
        super.activate(exclusive)
    }

    override func deactivate() {
        super.deactivate()
        NSColorPanel.shared.showsAlpha = false
    }
}
