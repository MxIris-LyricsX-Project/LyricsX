import AppKit
import SwiftUI

/// A button showing a font as "name - size" that opens the system font panel
/// to change it.
///
/// While the panel is open for this button, `NSFontManager` sends the panel's
/// changes to the button's `FontPanelTarget`, which converts the font the
/// bindings hold and writes the result back, then calls `onChange` with the
/// font before and after. Only the font's name and whole-point size are kept,
/// as the old preferences pane kept them.
struct FontPickerButton: View {
    @Binding
    private var fontName: String

    @Binding
    private var fontSize: Int

    private let onChange: ((_ oldFont: NSFont, _ newFont: NSFont) -> Void)?

    /// Kept for as long as the button is on screen: `NSFontManager` holds its
    /// target weakly.
    @State
    private var fontPanelTarget = FontPanelTarget()

    init(
        fontName: Binding<String>,
        fontSize: Binding<Int>,
        onChange: ((_ oldFont: NSFont, _ newFont: NSFont) -> Void)? = nil
    ) {
        _fontName = fontName
        _fontSize = fontSize
        self.onChange = onChange
    }

    var body: some View {
        let font = Self.font(named: fontName, size: fontSize)
        Button(action: showFontPanel) {
            Text(verbatim: "\(font.fontName) - \(Int(font.pointSize))")
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .onDisappear {
            fontPanelTarget.stopReceivingFontPanelChanges()
        }
    }

    private func showFontPanel() {
        let fontName = $fontName
        let fontSize = $fontSize
        let onChange = onChange
        fontPanelTarget.receiveFontPanelChanges(
            currentFont: {
                Self.font(named: fontName.wrappedValue, size: fontSize.wrappedValue)
            },
            applyFont: { oldFont, newFont in
                fontName.wrappedValue = newFont.fontName
                fontSize.wrappedValue = Int(newFont.pointSize)
                onChange?(oldFont, newFont)
            }
        )
    }

    /// The stored font, or the system font at the stored size when no
    /// installed font has the stored name.
    private static func font(named fontName: String, size fontSize: Int) -> NSFont {
        NSFont(name: fontName, size: CGFloat(fontSize)) ?? .systemFont(ofSize: CGFloat(fontSize))
    }
}

/// The object `NSFontManager` sends the font panel's changes to while a
/// `FontPickerButton` has the panel.
@MainActor
final class FontPanelTarget: NSObject, NSFontChanging {
    private var currentFont: (() -> NSFont)?
    private var applyFont: ((_ oldFont: NSFont, _ newFont: NSFont) -> Void)?

    /// Points the font panel at this target and opens it on the current font.
    func receiveFontPanelChanges(
        currentFont: @escaping () -> NSFont,
        applyFont: @escaping (_ oldFont: NSFont, _ newFont: NSFont) -> Void
    ) {
        self.currentFont = currentFont
        self.applyFont = applyFont
        let fontManager = NSFontManager.shared
        fontManager.target = self
        fontManager.setSelectedFont(currentFont(), isMultiple: false)
        fontManager.orderFrontFontPanel(self)
    }

    /// Closes the font panel if it is still sending its changes here, as the
    /// old font field did when it went away.
    func stopReceivingFontPanelChanges() {
        let fontManager = NSFontManager.shared
        guard fontManager.target === self else { return }
        fontManager.target = nil
        NSFontPanel.shared.close()
    }

    func changeFont(_ sender: NSFontManager?) {
        guard let fontManager = sender, let currentFont, let applyFont else { return }
        let oldFont = currentFont()
        let newFont = fontManager.convert(oldFont)
        applyFont(oldFont, newFont)
    }

    /// Only what the settings keep: the font and its size, not colours or
    /// effects.
    func validModesForFontPanel(_ fontPanel: NSFontPanel) -> NSFontPanel.ModeMask {
        [.face, .size, .collection]
    }
}
