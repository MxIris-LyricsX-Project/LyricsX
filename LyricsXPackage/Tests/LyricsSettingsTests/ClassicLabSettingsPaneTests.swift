import Foundation
import Testing

// The classic Lab pane lays the experiments out as the old window's Lab pane
// did: a centred note, a grid of right-aligned labels beside switches and
// controls in the old order, then the "Lyrics translation" and "Apple Music"
// boxes. The old pane was taller than the window would grow, so its content
// sits in a vertical scroll view capped at 782 pt — the old fallback height —
// that opens at the top. The pane lays out the sidebar pages' shared
// controls and keeps their page models as the Translation and Apple Music
// pages do; System Translation's download prompt needs its downloader in the
// pane's view tree, outside the scrolling content, so scrolling never takes
// it away. The pane is in the app target, so this reads its source; how it
// looks is checked against the old window's inventory.

private func source(of relativePath: String) throws -> String {
    try ApplicationSource.text(of: relativePath)
}

private let classicLabPanePath = "LyricsX/Settings/ClassicPanes/ClassicLabSettingsPane.swift"

/// Whether `patterns` all appear in `text`, in this order; a pattern missing
/// from it is recorded as an issue.
private func appearInOrder(_ patterns: [String], in text: Substring) -> Bool {
    var searchStart = text.startIndex
    for pattern in patterns {
        guard let range = text.range(of: pattern, range: searchStart ..< text.endIndex) else {
            Issue.record("no \(pattern) after the patterns before it in \(text)")
            return false
        }
        searchStart = range.upperBound
    }
    return true
}

@Test
func classicLabPaneScrollsPastTheCap() throws {
    let pane = try source(of: classicLabPanePath)
    #expect(pane.contains("id: ClassicSettingsPaneIdentifier.lab.rawValue"))
    #expect(!pane.contains("Text(verbatim: Self.title)"), "the pane still shows its placeholder")

    // The body is the classic panes' vertical scroll view — never sideways —
    // no taller than the cap; past it the content scrolls inside the pane.
    #expect(pane.firstMatch(of: /private static let maximumContentHeight: CGFloat = 782\b/) != nil)
    let body = try ApplicationSource.closureBody(startingWith: "var body: some View {", in: pane)
    let scrollView = try ApplicationSource.viewExpression(startingWith: "ClassicSettingsPaneScrollView {", in: String(body))
    #expect(
        body.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("ClassicSettingsPaneScrollView {"),
        "the pane's content is not in a vertical scroll view: \(body)"
    )
    #expect(scrollView.modifiers(named: "frame") == [".frame(maxHeight: Self.maximumContentHeight)"])
    #expect(scrollView.trailingClosures.first?.trimmingCharacters(in: .whitespacesAndNewlines) == "content")
    #expect(pane.firstMatch(of: /\.defaultScrollAnchor\(/) == nil, "the scroll view does not open at the top")

    // The content: the note, then the grid in the old row order, then the
    // two boxes.
    let content = try ApplicationSource.closureBody(startingWith: "private var content: some View {", in: pane)
    #expect(appearInOrder([
        #"Text("Here are some experimental features that may not be stable enough, and may be removed in the future.")"#,
        ".multilineTextAlignment(.center)",
        #"Toggle("Use system wide now playing application", isOn: $lab.useSystemWideNowPlaying)"#,
        "NowPlayingApplicationsButton()",
        #"Toggle("Automatically generate furigana for Japanese lyrics", isOn: $desktopLyrics.desktopLyricsEnableFurigana)"#,
        #"Toggle("Use source-provided kana when available", isOn: $desktopLyrics.desktopLyricsUseSourceKana)"#,
        ".disabled(!desktopLyrics.desktopLyricsEnableFurigana)",
        #"Toggle("Automatically generate romaji for Japanese lyrics", isOn: $desktopLyrics.desktopLyricsEnableRomajin)"#,
        #"Toggle("Enable Touch Bar lyrics", isOn: $menuBar.touchBarLyricsEnabled)"#,
        #"Button("Customize TouchBar")"#,
        "NSApplication.shared.toggleTouchBarCustomizationPalette(nil)",
        ".disabled(!menuBar.touchBarLyricsEnabled)",
        #"label(Text("Write lyrics to iTunes:"))"#,
        #"Toggle("With translation", isOn: $lab.writeiTunesWithTranslation)"#,
        #"Toggle("Convert to plain LRC (no karaoke)", isOn: $lab.writeiTunesConvertToPlainLRC)"#,
        #"Toggle("Automatically", isOn: $lab.writeToiTunesAutomatically)"#,
        #"Toggle("Combine menubar icon with menubar lyrics", isOn: $menuBar.combinedMenubarLyrics)"#,
        #"Toggle("Show playback controls in menu bar", isOn: $menuBar.menuBarPlaybackControlsEnabled)"#,
        #"Toggle("Hide menu bar lyrics when paused", isOn: $menuBar.menuBarHidesLyricsWhenPaused)"#,
        #"Toggle("Show karaoke progress in menu bar lyrics", isOn: $menuBar.menuBarKaraokeProgressEnabled)"#,
        "MenuBarKaraokeColorRow {",
        ".padding(.leading, Self.checkboxTitleIndentation)",
        #"Toggle("Use Apple Music-style lyrics window", isOn: $lyricsWindow.useAppleMusicLyricsWindow)"#,
        #"Toggle("Boost lyrics whose cover art matches the playing track", isOn: $lyricsSources.artworkSimilarityBoostEnabled)"#,
        #"Toggle("Use a higher-resolution cover in the Apple Music-style window", isOn: $lyricsSources.highResolutionPanelArtworkEnabled)"#,
        #"label(Text("Search Lyrics layout:"))"#,
        "SearchLyricsPanelLayoutPicker {",
        #"label(Text("Musixmatch Lyrics:"))"#,
        #"LyricsSourceTokenTextField(token: .musixmatch, prompt: Text("Enter usertoken"))"#,
        "translationBox",
        "appleMusicBox",
    ], in: content))
    #expect(
        pane.firstMatch(of: /Grid\(alignment: \.leadingFirstTextBaseline, horizontalSpacing: Self\.columnSpacing/) != nil,
        "the rows are not one grid of labels and controls"
    )
    #expect(pane.firstMatch(of: /private static let labelColumnWidth: CGFloat = 150\b/) != nil)
    #expect(pane.firstMatch(of: /private static let controlColumnWidth: CGFloat = 350\b/) != nil)

    // The two boxes, each a grid of its own: 138 + 338.
    let translationBox = try ApplicationSource.closureBody(startingWith: "private var translationBox: some View {", in: pane)
    #expect(appearInOrder([
        "GroupBox {",
        #"boxLabel(Text("Display language:"))"#,
        "TranslationSettingsControls.DisplayLanguageField(model: translationModel)",
        #"boxLabel(Text("Translation:"))"#,
        "TranslationSettingsControls.EnginePicker(model: translationModel)",
        #"boxLabel(Text("Target language:"))"#,
        "TranslationSettingsControls.TargetLanguageField(model: translationModel)",
        "TranslationSettingsControls.StatusRow(model: translationModel)",
        #"Text("Lyrics translation")"#,
    ], in: translationBox))
    let appleMusicBox = try ApplicationSource.closureBody(startingWith: "private var appleMusicBox: some View {", in: pane)
    #expect(appearInOrder([
        "GroupBox {",
        "AppleMusicSettingsControls.NameRecoveryToggle {",
        #"Text("Recover original song and artist names via MusicKit (Apple Music only)")"#,
        #"boxLabel(Text("User Token:"))"#,
        #"LyricsSourceTokenTextField(token: .appleMusicMediaUser, prompt: Text("Paste media-user-token from music.apple.com"))"#,
        "AppleMusicTokenStatusView(status: appleMusicModel.tokenStatus, checkAgain: appleMusicModel.checkTokenAgain)",
        #"boxLabel(Text("Storefront:"))"#,
        #"AppleMusicSettingsControls.OverrideTextField(\.appleMusicStorefront, prompt: Text("Auto-detect (e.g. cn, us, jp)"))"#,
        #"boxLabel(Text("Lyrics Language:"))"#,
        #"AppleMusicSettingsControls.OverrideTextField(\.appleMusicLanguage, prompt: Text("System default (e.g. zh-Hans, ja-JP)"))"#,
        #"Text("Apple Music")"#,
    ], in: appleMusicBox))
    #expect(pane.firstMatch(of: /private static let boxLabelColumnWidth: CGFloat = 138\b/) != nil)
    #expect(pane.firstMatch(of: /private static let boxControlColumnWidth: CGFloat = 338\b/) != nil)
}

/// The two switches that need a newer macOS take their state from the same
/// policies as the sidebar pages, for this system, and the classic pane
/// says what they need in a tooltip, as the old pane did.
@Test
func classicLabPaneGatesSwitchesByTheSidebarPagesPolicies() throws {
    let pane = try source(of: classicLabPanePath)

    let karaokeStates = #/let (\w+) = MenuBarKaraokeProgressPolicy\.controlStates\(\s*for: menuBar,\s*isAvailable: MenuBarKaraokeProgressPolicy\.isAvailableOnThisSystem\s*\)/#
    let karaokeStatesName = try #require(pane.firstMatch(of: karaokeStates)?.output.1, "the pane does not ask the policy for the karaoke switch")
    let karaoke = try ApplicationSource.viewExpression(
        startingWith: #"Toggle("Show karaoke progress in menu bar lyrics", isOn: $menuBar.menuBarKaraokeProgressEnabled)"#,
        in: pane
    )
    #expect(karaoke.modifiers(named: "disabled") == [".disabled(!\(karaokeStatesName).isProgressToggleEnabled)"])
    #expect(
        karaoke.modifiers(named: "help").contains { $0.contains("MenuBarKaraokeProgressPolicy.isAvailableOnThisSystem") && $0.contains(#"Text("Requires macOS 26 or later")"#) },
        "the karaoke switch does not say it needs macOS 26"
    )

    let windowSwitch = #/static let (\w+) = AppleMusicLyricsWindowSwitchPolicy\.switchState\(\s*isAvailable: AppleMusicLyricsWindowSwitchPolicy\.isAvailableOnThisSystem\s*\)/#
    let windowSwitchName = try #require(pane.firstMatch(of: windowSwitch)?.output.1, "the pane does not ask the policy for the Apple Music-style window switch")
    let window = try ApplicationSource.viewExpression(
        startingWith: #"Toggle("Use Apple Music-style lyrics window", isOn: $lyricsWindow.useAppleMusicLyricsWindow)"#,
        in: pane
    )
    #expect(window.modifiers(named: "disabled") == [".disabled(!Self.\(windowSwitchName).isToggleEnabled)"])
    #expect(
        window.modifiers(named: "help").contains { $0.contains("Self.\(windowSwitchName).showsSystemRequirement") && $0.contains(#"Text("Requires macOS 15 or later")"#) },
        "the Apple Music-style window switch does not say it needs macOS 15"
    )

    // No version check of the pane's own: the rules stay in the package. The
    // one `#available` is the downloader's, which exists from macOS 26 only.
    #expect(pane.firstMatch(of: /ProcessInfo|operatingSystemVersion/) == nil, "the pane checks the system version itself")
    #expect(pane.matches(of: /#available/).count == 1, "the pane checks the system version itself")
}

@Test
func translationDownloaderIsMountedOnTheClassicLabPane() throws {
    let pane = try source(of: classicLabPanePath)
    #expect(pane.matches(of: /SystemTranslationLanguageDownloaderView\(/).count == 1, "the pane mounts the downloader other than once")

    // Behind the scroll view, never among the rows it scrolls: a row
    // scrolled away would take the downloader with it.
    let body = try ApplicationSource.closureBody(startingWith: "var body: some View {", in: pane)
    let scrollView = try ApplicationSource.viewExpression(startingWith: "ClassicSettingsPaneScrollView {", in: String(body))
    let content = try ApplicationSource.closureBody(startingWith: "private var content: some View {", in: pane)
    #expect(!content.contains("SystemTranslationLanguageDownloaderView("), "the downloader is in the scrolling content")
    let background = try #require(scrollView.modifiers(named: "background").first, "the scroll view has no background")
    #expect(appearInOrder([
        "if #available(macOS 26.0, *), let downloader = translationModel.systemTranslationLanguageDownloader {",
        "SystemTranslationLanguageDownloaderView(downloader: downloader)",
        #"#log(.debug, "The System Translation language downloader is in the page's view tree.")"#,
    ], in: background))
}

/// The pane keeps the Translation and Apple Music pages' models and runs
/// them as those pages do: started when it appears, the AI connection test
/// stopped when it goes away or the window closes, the token checked again
/// when it appears and whenever the window comes back. Only the pane on
/// screen hears the window come back, with no check of the pane's own:
/// `onSettingsWindowReopen` listens from when the pane appears until it goes
/// away (`showingTheSettingsWindowAgainTellsThePages`), and switching to
/// another tab makes the pane go away.
@Test
func classicLabPaneRunsTheTranslationAndAppleMusicModels() throws {
    let pane = try source(of: classicLabPanePath)
    #expect(pane.firstMatch(of: /@State\s+private var translationModel = TranslationSettingsPageModel\(\)/) != nil)
    #expect(pane.firstMatch(of: /@State\s+private var appleMusicModel = AppleMusicSettingsPageModel\(\)/) != nil)

    let body = try ApplicationSource.closureBody(startingWith: "var body: some View {", in: pane)
    let scrollView = try ApplicationSource.viewExpression(startingWith: "ClassicSettingsPaneScrollView {", in: String(body))
    let onAppear = try #require(scrollView.modifiers(named: "onAppear").first, "the pane does nothing when it appears")
    #expect(appearInOrder([
        "translationModel.start()",
        "appleMusicModel.start()",
        "appleMusicModel.checkTokenAgainIfOneIsStored()",
    ], in: onAppear))
    for modifierName in ["onDisappear", "onSettingsWindowClose"] {
        #expect(
            scrollView.modifiers(named: modifierName).contains { $0.contains("translationModel.stopConnectionTest()") },
            "\(modifierName) does not stop the connection test"
        )
    }
    let onReopen = try #require(scrollView.modifiers(named: "onSettingsWindowReopen").first, "the pane does not check the token when the window comes back")
    #expect(
        onReopen.firstMatch(of: /^\.onSettingsWindowReopen \{\s*appleMusicModel\.checkTokenAgainIfOneIsStored\(\)\s*\}$/) != nil,
        "the window coming back does not check the token, or checks it only sometimes: \(onReopen)"
    )
}
