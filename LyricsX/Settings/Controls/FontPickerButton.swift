import AppKit
import SwiftUI

/// A control showing a font as "name - size" that opens the system font panel
/// to change it: a push button in the sidebar style's forms, or, in the
/// classic style, the old window's read-only font field with the font panel's
/// button at its end.
///
/// While the panel is open for this control, `NSFontManager` sends the panel's
/// changes to the control's `FontPanelTarget`, which converts the font the
/// bindings hold and writes the result back, then calls `onChange` with the
/// font before and after. Only the font's name and whole-point size are kept,
/// as the old preferences pane kept them.
struct FontPickerButton: View {
    /// How the control looks; both looks open the font panel the same way.
    enum Style {
        /// A push button titled with the font.
        case button
        /// A read-only text field showing the font, with a button at its
        /// trailing end that opens the font panel. VoiceOver reads the field
        /// by `accessibilityLabel`, the label its row shows beside it; the
        /// field's text is only the font.
        case field(accessibilityLabel: String)
    }

    private let style: Style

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
        style: Style = .button,
        fontName: Binding<String>,
        fontSize: Binding<Int>,
        onChange: ((_ oldFont: NSFont, _ newFont: NSFont) -> Void)? = nil
    ) {
        self.style = style
        _fontName = fontName
        _fontSize = fontSize
        self.onChange = onChange
    }

    var body: some View {
        let font = Self.font(named: fontName, size: fontSize)
        let fontDescription = "\(font.fontName) - \(Int(font.pointSize))"
        Group {
            switch style {
            case .button:
                Button(action: showFontPanel) {
                    Text(verbatim: fontDescription)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            case let .field(accessibilityLabel):
                FontField(text: fontDescription, accessibilityLabel: accessibilityLabel, showFontPanel: showFontPanel)
            }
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

/// The classic style's font field, as the old window drew it: a bezeled text
/// field nobody can edit or select, showing the font, with a borderless button
/// at its trailing end that opens the font panel.
private struct FontField: NSViewRepresentable {
    typealias Coordinator = FontFieldButtonTarget

    /// The old field's width; its height is the text field's own.
    private static let width: CGFloat = 260

    let text: String
    let accessibilityLabel: String
    let showFontPanel: () -> Void

    func makeCoordinator() -> FontFieldButtonTarget {
        FontFieldButtonTarget()
    }

    func makeNSView(context: Context) -> NSTextField {
        let textField = NSTextField(string: text)
        textField.isEditable = false
        textField.isSelectable = false
        textField.isBezeled = true
        textField.bezelStyle = .squareBezel
        textField.drawsBackground = true
        textField.alignment = .center
        textField.lineBreakMode = .byTruncatingMiddle
        textField.usesSingleLineMode = true
        textField.focusRingType = .none

        let fontPanelButton = NSButton(
            image: .latinTextFormatSymbol,
            target: context.coordinator,
            action: #selector(FontFieldButtonTarget.performAction(_:))
        )
        fontPanelButton.isBordered = false
        fontPanelButton.imagePosition = .imageOnly
        fontPanelButton.imageScaling = .scaleProportionallyDown
        fontPanelButton.contentTintColor = .secondaryLabelColor
        let showFontsTitle = String(localized: "Show Fonts", comment: "Help and accessibility label of the button at the end of the classic settings window's font field, which opens the font panel.")
        fontPanelButton.toolTip = showFontsTitle
        fontPanelButton.setAccessibilityLabel(showFontsTitle)
        fontPanelButton.translatesAutoresizingMaskIntoConstraints = false
        textField.addSubview(fontPanelButton)
        NSLayoutConstraint.activate([
            fontPanelButton.topAnchor.constraint(equalTo: textField.topAnchor, constant: 1),
            fontPanelButton.bottomAnchor.constraint(equalTo: textField.bottomAnchor, constant: -1),
            fontPanelButton.trailingAnchor.constraint(equalTo: textField.trailingAnchor, constant: -1),
            fontPanelButton.widthAnchor.constraint(equalTo: fontPanelButton.heightAnchor),
        ])
        return textField
    }

    func updateNSView(_ textField: NSTextField, context: Context) {
        context.coordinator.action = showFontPanel
        textField.stringValue = text
        textField.setAccessibilityLabel(accessibilityLabel)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView textField: NSTextField, context: Context) -> CGSize? {
        CGSize(width: Self.width, height: textField.intrinsicContentSize.height)
    }
}

/// The target of the font field's button, which runs what the latest update
/// of the field gave it.
@MainActor
final class FontFieldButtonTarget: NSObject {
    var action: () -> Void = {}

    @objc
    func performAction(_ sender: NSButton) {
        action()
    }
}

extension NSImage {
    /// `textformat` with its script variant pinned to Latin. From macOS 15
    /// the system draws the symbol as 格式 in a Chinese interface; the old
    /// window pinned it too, for its Display tab and its font field.
    static var latinTextFormatSymbol: NSImage {
        let symbol = NSImage(systemSymbolName: "textformat", accessibilityDescription: nil) ?? NSImage()
        return symbol.withLocale(Locale(identifier: "en"))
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
