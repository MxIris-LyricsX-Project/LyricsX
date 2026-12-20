import AppKit
import FoundationToolbox
import LyricsFoundation
import LyricsAppCore
import LyricsSettings
import SwiftUI
import UIFoundationSettingsUI

/// The classic settings window's Lab pane, laid out as the old window's: a
/// note, a grid of right-aligned labels beside the experiments — the
/// system-wide now playing app, Japanese readings, Touch Bar lyrics, writing
/// into Music, the menu bar, the Apple Music-style window, the cover art
/// bonus, the Search Lyrics panel's layout and the Musixmatch token — then
/// the lyrics translation and Apple Music boxes.
///
/// It holds what the sidebar style's Menu Bar, Translation, Apple Music and
/// Lab pages hold, and the switches the Lyrics Window and Lyrics Sources
/// pages took from the old Lab pane, through the same bindings, shared
/// controls and policies. Like the Translation and Apple Music pages it keeps
/// their page models: it starts them when it appears, stops the AI connection
/// test when it goes away or the window closes, and checks the Apple Music
/// token again when it appears and when the window comes back with it on
/// screen.
///
/// The old pane was taller than the window would grow, so the content
/// scrolls inside the pane past `maximumContentHeight`, the old fallback
/// height, and opens at the top. System Translation's download prompt can
/// only come from a SwiftUI view in a window, so the downloader sits behind
/// the scroll view for as long as the pane is on screen, never among the
/// rows it scrolls.
@Loggable(subsystem: "com.JH.LyricsX.diagnostics", category: "ClassicLabSettingsPane")
struct ClassicLabSettingsPane: View {
    static var settingsPage: SettingsPage {
        SettingsPage(
            title,
            id: ClassicSettingsPaneIdentifier.lab.rawValue,
            plainSymbol: "flask"
        ) {
            ClassicLabSettingsPane()
        }
    }

    private static var title: String {
        String(localized: "Lab", comment: "Title of the settings page for experimental features.")
    }

    /// The old pane's height when the General pane could not be measured;
    /// past it the content scrolls.
    private static let maximumContentHeight: CGFloat = 782

    /// The old window's columns: right-aligned labels, then the controls.
    private static let labelColumnWidth: CGFloat = 150
    private static let controlColumnWidth: CGFloat = 350
    private static let columnSpacing: CGFloat = 20

    /// The columns of the grids inside the two boxes.
    private static let boxLabelColumnWidth: CGFloat = 138
    private static let boxControlColumnWidth: CGFloat = 338

    // The old pane's vertical layout, from its grid (`jUN-mS-kOf` in
    // the old window's storyboard at 0de42b3b), the Apple Music box's grid
    // (`AMB-Gd-001`) and the translation box the old Lab pane
    // built in code to match it. The controls keep SwiftUI's sizes; the space
    // between them is the old pane's.

    /// The old pane's margins around the grid, which the pane kept when it
    /// moved the grid into a scroll view.
    private static let contentInsets = EdgeInsets(top: 20, leading: 75, bottom: 20, trailing: 20)

    /// Every row of the grid — the note at the top and the two boxes
    /// included — had 5 pt of top padding, and the rows were 8 pt apart:
    /// 13 pt between rows, 5 pt above the first.
    private static let rowTopPadding: CGFloat = 5
    private static let rowSpacing: CGFloat = 8 + rowTopPadding

    /// The Musixmatch row was 30 pt tall, its label and field centred in it.
    private static let musixmatchRowHeight: CGFloat = 30

    /// Inside each box: its grid 8 pt from the box's top and bottom, rows
    /// 6 pt apart, and the rows of a label and a field or pop-up button 28 pt
    /// tall with both centred.
    private static let boxVerticalInset: CGFloat = 8
    private static let boxRowSpacing: CGFloat = 6
    private static let boxFieldRowHeight: CGFloat = 28

    /// How far the karaoke colour row is indented: to where a checkbox's
    /// title starts, less the colour well's own margin, as the old pane
    /// measured it, so the row sits under the switch it belongs to.
    private static let checkboxTitleIndentation: CGFloat = {
        let checkbox = NSButton(checkboxWithTitle: "Show karaoke progress in menu bar lyrics", target: nil, action: nil)
        checkbox.sizeToFit()
        let titleRect = checkbox.cell?.titleRect(forBounds: checkbox.bounds) ?? .zero
        return max(0, titleRect.minX - 8)
    }()

    /// The Apple Music-style window is built on macOS 15 API.
    private static let appleMusicLyricsWindowSwitch = AppleMusicLyricsWindowSwitchPolicy.switchState(
        isAvailable: AppleMusicLyricsWindowSwitchPolicy.isAvailableOnThisSystem
    )

    @Setting(\.lab)
    private var lab

    @Setting(\.desktopLyrics)
    private var desktopLyrics

    @Setting(\.menuBar)
    private var menuBar

    @Setting(\.lyricsWindow)
    private var lyricsWindow

    @Setting(\.lyricsSources)
    private var lyricsSources

    @State
    private var translationModel = TranslationSettingsPageModel()

    @State
    private var appleMusicModel = AppleMusicSettingsPageModel()

    var body: some View {
        ClassicSettingsPaneScrollView {
            content
        }
        .frame(maxHeight: Self.maximumContentHeight)
        .background {
            if #available(macOS 26.0, *), let downloader = translationModel.systemTranslationLanguageDownloader {
                SystemTranslationLanguageDownloaderView(downloader: downloader)
                    .onAppear {
                        #log(.debug, "The System Translation language downloader is in the page's view tree.")
                    }
                    .onDisappear {
                        #log(.debug, "The System Translation language downloader left the page's view tree.")
                    }
            }
        }
        .onAppear {
            translationModel.start()
            appleMusicModel.start()
            // A token can expire while the app runs; what the row says should
            // be what Apple Music says now, not what it said at launch.
            appleMusicModel.checkTokenAgainIfOneIsStored()
        }
        .onDisappear {
            translationModel.stopConnectionTest()
        }
        // The pane stays in the window while it is closed, so closing the
        // window does what leaving the pane does, and the window coming back
        // does what the pane appearing does. Only the selected tab hears the
        // window come back: these listen from when the pane appears until it
        // goes away, and switching tabs makes the pane go away.
        .onSettingsWindowClose {
            translationModel.stopConnectionTest()
        }
        .onSettingsWindowReopen {
            appleMusicModel.checkTokenAgainIfOneIsStored()
        }
    }

    // MARK: - Content

    private var content: some View {
        let karaokeProgressControlStates = MenuBarKaraokeProgressPolicy.controlStates(
            for: menuBar,
            isAvailable: MenuBarKaraokeProgressPolicy.isAvailableOnThisSystem
        )
        return VStack(spacing: Self.rowSpacing) {
            Text("Here are some experimental features that may not be stable enough, and may be removed in the future.")
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)

            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: Self.columnSpacing, verticalSpacing: Self.rowSpacing) {
                GridRow {
                    emptyLabel
                    control {
                        Toggle("Use system wide now playing application", isOn: $lab.useSystemWideNowPlaying)
                    }
                }
                GridRow {
                    emptyLabel
                    control {
                        NowPlayingApplicationsButton()
                    }
                }
                GridRow {
                    emptyLabel
                    control {
                        Toggle("Automatically generate furigana for Japanese lyrics", isOn: $desktopLyrics.desktopLyricsEnableFurigana)
                    }
                }
                GridRow {
                    emptyLabel
                    control {
                        Toggle("Use source-provided kana when available", isOn: $desktopLyrics.desktopLyricsUseSourceKana)
                            .disabled(!desktopLyrics.desktopLyricsEnableFurigana)
                    }
                }
                GridRow {
                    emptyLabel
                    control {
                        Toggle("Automatically generate romaji for Japanese lyrics", isOn: $desktopLyrics.desktopLyricsEnableRomajin)
                    }
                }
                GridRow {
                    emptyLabel
                    control {
                        Toggle("Enable Touch Bar lyrics", isOn: $menuBar.touchBarLyricsEnabled)
                    }
                }
                GridRow {
                    emptyLabel
                    control {
                        Button("Customize TouchBar") {
                            NSApplication.shared.toggleTouchBarCustomizationPalette(nil)
                        }
                        .disabled(!menuBar.touchBarLyricsEnabled)
                    }
                }
                GridRow {
                    label(Text("Write lyrics to iTunes:"))
                    control {
                        Toggle("With translation", isOn: $lab.writeiTunesWithTranslation)
                    }
                }
                GridRow {
                    emptyLabel
                    control {
                        Toggle("Convert to plain LRC (no karaoke)", isOn: $lab.writeiTunesConvertToPlainLRC)
                    }
                }
                GridRow {
                    emptyLabel
                    control {
                        Toggle("Automatically", isOn: $lab.writeToiTunesAutomatically)
                    }
                }
                GridRow {
                    emptyLabel
                    control {
                        Toggle("Combine menubar icon with menubar lyrics", isOn: $menuBar.combinedMenubarLyrics)
                    }
                }
                GridRow {
                    emptyLabel
                    control {
                        Toggle("Show playback controls in menu bar", isOn: $menuBar.menuBarPlaybackControlsEnabled)
                    }
                }
                GridRow {
                    emptyLabel
                    control {
                        Toggle("Hide menu bar lyrics when paused", isOn: $menuBar.menuBarHidesLyricsWhenPaused)
                    }
                }
                GridRow {
                    emptyLabel
                    control {
                        Toggle("Show karaoke progress in menu bar lyrics", isOn: $menuBar.menuBarKaraokeProgressEnabled)
                            .disabled(!karaokeProgressControlStates.isProgressToggleEnabled)
                            .help(MenuBarKaraokeProgressPolicy.isAvailableOnThisSystem ? Text(verbatim: "") : Text("Requires macOS 26 or later"))
                    }
                }
                GridRow {
                    emptyLabel
                    control {
                        MenuBarKaraokeColorRow {
                            Text("Karaoke progress color")
                        }
                        .labelsHidden()
                        .padding(.leading, Self.checkboxTitleIndentation)
                    }
                }
                GridRow {
                    emptyLabel
                    control {
                        Toggle("Use Apple Music-style lyrics window", isOn: $lyricsWindow.useAppleMusicLyricsWindow)
                            .disabled(!Self.appleMusicLyricsWindowSwitch.isToggleEnabled)
                            .help(Self.appleMusicLyricsWindowSwitch.showsSystemRequirement ? Text("Requires macOS 15 or later") : Text(verbatim: ""))
                    }
                }
                GridRow {
                    emptyLabel
                    control {
                        Toggle("Boost lyrics whose cover art matches the playing track", isOn: $lyricsSources.artworkSimilarityBoostEnabled)
                    }
                }
                GridRow {
                    emptyLabel
                    control {
                        Toggle("Use a higher-resolution cover in the Apple Music-style window", isOn: $lyricsSources.highResolutionPanelArtworkEnabled)
                    }
                }
                GridRow {
                    label(Text("Search Lyrics layout:"))
                    control {
                        SearchLyricsPanelLayoutPicker {
                            Text("Search Lyrics layout:")
                        }
                        .labelsHidden()
                        .fixedSize()
                    }
                }
                GridRow {
                    label(Text("Musixmatch Lyrics:"))
                    control {
                        LyricsSourceTokenTextField(token: .musixmatch, prompt: Text("Enter usertoken")) {
                            Text("Musixmatch Lyrics:")
                        }
                        .labelsHidden()
                    }
                }
                .classicGridRowHeight(Self.musixmatchRowHeight)
            }

            translationBox
            appleMusicBox
        }
        .frame(width: Self.labelColumnWidth + Self.columnSpacing + Self.controlColumnWidth)
        .padding(.top, Self.rowTopPadding)
        .padding(Self.contentInsets)
    }

    // MARK: - Boxes

    private var translationBox: some View {
        GroupBox {
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: Self.columnSpacing, verticalSpacing: Self.boxRowSpacing) {
                GridRow {
                    boxLabel(Text("Display language:"))
                    boxControl {
                        TranslationSettingsControls.DisplayLanguageField(model: translationModel) {
                            Text("Display language:")
                        }
                        .labelsHidden()
                    }
                }
                .classicGridRowHeight(Self.boxFieldRowHeight)
                GridRow {
                    boxLabel(Text("Translation:"))
                    boxControl {
                        TranslationSettingsControls.EnginePicker(model: translationModel)
                    }
                }
                .classicGridRowHeight(Self.boxFieldRowHeight)
                GridRow {
                    boxLabel(Text("Target language:"))
                    boxControl {
                        TranslationSettingsControls.TargetLanguageField(model: translationModel) {
                            Text("Target language:")
                        }
                        .labelsHidden()
                    }
                }
                .classicGridRowHeight(Self.boxFieldRowHeight)
                GridRow {
                    emptyLabel
                    boxControl {
                        TranslationSettingsControls.StatusRow(model: translationModel)
                    }
                }
            }
            .padding(.vertical, Self.boxVerticalInset)
            .frame(maxWidth: .infinity, alignment: .leading)
        } label: {
            Text("Lyrics translation")
        }
    }

    private var appleMusicBox: some View {
        GroupBox {
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: Self.columnSpacing, verticalSpacing: Self.boxRowSpacing) {
                GridRow {
                    emptyLabel
                    boxControl {
                        AppleMusicSettingsControls.NameRecoveryToggle {
                            Text("Recover original song and artist names via MusicKit (Apple Music only)")
                        }
                    }
                }
                GridRow {
                    boxLabel(Text("User Token:"))
                    boxControl {
                        LyricsSourceTokenTextField(token: .appleMusicMediaUser, prompt: Text("Paste media-user-token from music.apple.com")) {
                            Text("User Token:")
                        }
                        .labelsHidden()
                    }
                }
                .classicGridRowHeight(Self.boxFieldRowHeight)
                GridRow {
                    emptyLabel
                    boxControl {
                        AppleMusicTokenStatusView(status: appleMusicModel.tokenStatus, checkAgain: appleMusicModel.checkTokenAgain)
                    }
                }
                GridRow {
                    boxLabel(Text("Storefront:"))
                    boxControl {
                        AppleMusicSettingsControls.OverrideTextField(\.appleMusicStorefront, prompt: Text("Auto-detect (e.g. cn, us, jp)")) {
                            Text("Storefront:")
                        }
                        .labelsHidden()
                    }
                }
                .classicGridRowHeight(Self.boxFieldRowHeight)
                GridRow {
                    boxLabel(Text("Lyrics Language:"))
                    boxControl {
                        AppleMusicSettingsControls.OverrideTextField(\.appleMusicLanguage, prompt: Text("System default (e.g. zh-Hans, ja-JP)")) {
                            Text("Lyrics Language:")
                        }
                        .labelsHidden()
                    }
                }
                .classicGridRowHeight(Self.boxFieldRowHeight)
            }
            .padding(.vertical, Self.boxVerticalInset)
            .frame(maxWidth: .infinity, alignment: .leading)
        } label: {
            Text("Apple Music")
        }
    }

    // MARK: - Grid cells

    /// A row's label, right-aligned in the label column.
    private func label(_ text: Text) -> some View {
        text
            .frame(width: Self.labelColumnWidth, alignment: .trailing)
            .gridColumnAlignment(.trailing)
    }

    /// A row's label in a box's grid.
    private func boxLabel(_ text: Text) -> some View {
        text
            .frame(width: Self.boxLabelColumnWidth, alignment: .trailing)
            .gridColumnAlignment(.trailing)
    }

    /// The label column of a row that has none: a whole-row control sits in
    /// the control column.
    private var emptyLabel: some View {
        Color.clear
            .gridCellUnsizedAxes([.horizontal, .vertical])
    }

    /// A control in the control column, which keeps its width: a long
    /// checkbox title wraps rather than widening the column.
    private func control<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: Self.controlColumnWidth, alignment: .leading)
    }

    /// A control in a box's control column.
    private func boxControl<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: Self.boxControlColumnWidth, alignment: .leading)
    }
}
