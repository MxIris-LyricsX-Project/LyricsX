# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

LyricsX is a macOS menu-bar application (`LSUIElement`; it has a Dock icon and a menu bar only while the lyrics panel, the settings or the search panel is open, see `Documentations/Internal/WindowsAndDockIcon.md`) that automatically searches, downloads, and displays synchronized lyrics for the currently playing song. It supports multiple music players and lyrics sources, with desktop karaoke overlay and menu-bar lyrics display. This is a personally maintained fork of `ddddxxx/LyricsX`.

- **Platform**: macOS 14+ only; the desktop widget needs macOS 15+
- **Language**: Swift 5 (project setting), Swift 6.2 toolchain (Package.swift)
- **Bundle ID**: `com.JH.LyricsX`

## Build Commands

**Prefer workspace build when available.** If `../MxIris-LyricsX-Project.xcworkspace` exists (the umbrella workspace that aggregates `LyricsKit`, `MusicPlayer`, `mediaremote-adapter`, and this project), build via `--workspace ../MxIris-LyricsX-Project.xcworkspace` instead of `--project LyricsX.xcodeproj`. This resolves all sibling packages as local checkouts. Fall back to the project-only commands below when the workspace is absent.

```bash
# Workspace build (preferred when ../MxIris-LyricsX-Project.xcworkspace exists)
swift-xcode-build build --workspace ../MxIris-LyricsX-Project.xcworkspace --scheme LyricsX --configuration Debug

# Project-only build (fallback — Debug)
swift-xcode-build build --project LyricsX.xcodeproj --scheme LyricsX --configuration Debug

# Project-only build (fallback — Release)
swift-xcode-build build --project LyricsX.xcodeproj --scheme LyricsX --configuration Release

# Archive (triggers post-archive export + notarization script)
xcodebuild -project LyricsX.xcodeproj -scheme LyricsX -configuration Release archive
```

**Building needs the Metal toolchain installed.** `LyricsAppleMusicUI`
compiles `ArtworkGradientShaders.metal`, and from Xcode 26 the Metal toolchain
is a separately downloadable component rather than part of Xcode itself, so a
fresh machine fails with `cannot execute tool 'metal' due to missing Metal
Toolchain`. Install it once with `xcodebuild -downloadComponent MetalToolchain`.
`release.yml` does the same check before its build step, because the GitHub
macOS runner images have had the component come and go depending on the pinned
Xcode version.

There are no automated tests configured in the Xcode scheme, and no GitHub
Actions workflow runs on pull requests — `release.yml` is tag-triggered only, so
the package tests below are the only automated gate and they have to be run by
hand.

`LyricsXPackage` has seven suites (`LyricsAppCoreTests`, `LyricsFoundationTests`,
`LyricsSettingsTests`, `LyricsWidgetSharedTests`, `LyricsAppleMusicUITests`,
`MenuBarLyricsTests`, `LyricsQuickLookTests`). `LyricsFoundationTests` covers the pure
policies — lyrics storage destinations and what rejecting lyrics may take
with it (LyricsX's library file, and Music's lyrics only while they are
still the text LyricsX wrote there), what automatic writing may replace in
Music (`MusicLyricsWriteRecord`: an empty field, or the text LyricsX wrote
there itself, remembered across launches), editing eligibility, HUD window configuration and its font fallback,
playback-position preservation, candidate-pool ordering, the manual-selection
override table, which track picked results belong to, the search panel's
selection, when it searches again for a newly playing track and when its
preview marks the playing line (`LyricsSearchPanelResults`), which of its two
layouts the `LyricsSearchPanelLayout` key picks (split unless it says
stacked; the settings window's Lab page writes it), when a panel in a layout the key no longer
picks is rebuilt in the one it does — at once, open or closed, but not while
its window is in full screen or in the Dock (`LyricsSearchPanelLayoutSwitch`)
— and what showing the panel does: only a closed panel, or a rebuilt one,
gets the cursor put in its title field, a panel minimized in the Dock
counting as open (`LyricsSearchPanelOpening`) —
that the stacked layout's results table fits the panel from the start, its
columns starting at their minimum widths, with the selected row inset and
rounded (`LyricsSearchResultsTable`, headless; red on the old starting
widths, which were wider than the table at the panel's default size, so
AppKit took it for a table that scrolls sideways and drew the selection
square) — how a result's score reads there with the boosts set apart and left
out when they add nothing (`LyricsSearchResultScoreText`), which tags a result
gets — inline time tags and Apple Music's syllable timing both count as word
timing (`LyricsSearchResultFeatures`) — which source a result's service name
names, for its colour dot (`ServiceID(serviceName:)`), how the old settings
window's bindings read archived colours (`SecureColorUnarchiveTransformer`:
what earlier versions saved reads back unchanged, what it writes still reads
there, and anything but a colour reads as none instead of raising, as
`NSSecureUnarchiveFromDataTransformer` would; nothing in the app uses it since
proposal 0006 removed those bindings, and it stays with its tests until it is
deleted or finds a use), what a search result dragged
out of the panel leaves (`LyricsFilePromiseProvider`: the text ahead of the
file promise on the pasteboard, a file under the name it is given in a
folder, the LRC text in a text editor, a failed write handed back) and the
name it is given (`LyricsStoragePolicy.draggedResultFileName`: the title and
artist on the result's row, always with `.lrcx`; red on the old name, which
came from the applied track only and dropped a result nobody applied as
"Unknown" without an extension), which
item the
status menu's Local Lyrics submenu checks — the
track's embedded lyrics or a file, worked out from the lyrics on screen alone
(`LocalLyricsSource`) — how a lyrics search ended, and the source-ordering modes (including
the property tests that keep the ordering transitive) and dragging a source to
another place in the list, which lyrics sources the user switched off
(`LyricsSourceSwitches`: every source on unless listed, a newer build's
unknown identifiers kept), which lyrics source the playing app runs and what
its bonus does to the ranking (`PlayerLyricsSourcePolicy`: QQ Music's Mac and
iPad builds both map to QQMusic, WeChat to nothing; QQ Music's own copy of a
song moves ahead of Kugou's, another song stays behind), what the menu bar's lyric line shows when there is
no line to show, how much of a line its inline time tags say is sung (the menu
bar's karaoke progress, and the search panel preview's), which parts of a desktop lyrics line get Japanese
annotations and how a word's reading spreads over its kanji
(`JapaneseAnnotationScope`, `FuriganaAlignment`: a Chinese line that borrows
の stays unannotated, ヶ月 keeps its furigana), which standard item the status menu's custom row lines its
label up with and the per-release insets it falls back to, where a step of
that row's lyrics offset lands (the next multiple of 100 ms, so an offset
the lyrics came with, such as Kugou's 51 ms, steps back to 0), the offset set
for a track until its lyrics' source holds it (`TrackLyricsOffsets`: matched to
the lyrics by a fingerprint, oldest forgotten first), moving that offset into
the line times for other players, which ignore `[offset:]`
(`Lyrics.withOffsetInLineTimes`: `nil`, and so a tag, when two lines would meet
at zero and lose their translations, or when words have times of their own,
as in enhanced LRC; red on #228's rule, which let both through),
shifting the text Music supplied in place (`EmbeddedLyricsWriteBack`), plus the lyrics
translation policies (the engine choice and its migration from the AI switch,
AI request encoding and batch boundaries, when AI translation stops waiting for
the automatic search, reusing a saved copy's translations, also after the
source's times took the offset in, what either engine
keeps of an answer: one line, never a line handed back unchanged, and that a
translation leaves the lyrics' ranking as it was), and the panel's
high-resolution cover: that a cover and its 100-pixel thumbnail fingerprint
alike (`ArtworkFingerprint`, red on the old fingerprint that drew covers
straight into the 9×8 hash grid), and the NetEase catalogue search it asks
alongside the iTunes Store, plus the lyrics offsets kept per player and output
device (`PlaybackRouteLyricsOffsets`) and what an output device's offset is
kept under: its UID, except that every AirPlay output shares one identifier,
because Core Audio gives an AirPlay receiver a new UID for every connection,
and the Apple Music token check (`AppleMusicTokenCheck`): only an authorized
token lets Apple Music lyrics into the search, and the account's storefront
shows as a region name in the user's language; and that `StatusMessageRowView`,
the status row the old Lab pane put under the token field, settles in one
layout pass, red on its first version, which fed the message's width back as
its wrapping width and made AppKit give up on the pane's constraints (the
SwiftUI Apple Music page draws its own row, so the view has no user in the app
any more and stays with its tests until it is deleted or finds a use) —
and is fast and headless enough to run on every change. It also covers the
rules behind the settings pages that need `LyricsPolicies` or `LyricsTranslation`'s types: the
Lyrics Sources list (`LyricsSourceList`: rows drag only in a ranking mode that
uses the order, and a mode still sets the old priority checkbox), the
Translation page's engine menu, "Configure…" and "Download…"
(`LyricsTranslationSettingsPolicy`, the system version a parameter), the Apple
Music token status row (`AppleMusicTokenStatus`), and the AI translation sheet
(`AILyricsTranslationSettingsForm`: the key bound to the endpoint's host, a
blank key field keeping the saved key, "Save and Test", against an in-memory
Keychain). Its
`AudioOutputDeviceProbes` read this Mac's real Core Audio devices and print
them; run them while a HomePod is the output to see what Core Audio makes of
AirPlay on a new macOS release (why, and how to tell whether the UIDs still
change, is in `Documentations/Internal/PlaybackRouteLyricsOffset.md`). Its
`ArtworkFingerprintPriorityInversionProbes` fingerprint large JPEG covers from
User-initiated tasks under Thread Performance Checker and fail on any priority
inversion it reports: drawing a JPEG makes ImageIO wait on its hardware
decoder's lower-QoS thread, so covers are fingerprinted at utility through
`ArtworkFingerprint.computed(from:)`. They run only under `xcodebuild test`,
which inserts the checker, and skip themselves elsewhere; run them on any change
to how covers are fingerprinted:

```bash
cd LyricsXPackage && TEST_RUNNER_PERFC_LOG_REPORTS_TO_OSLOG=1 xcodebuild test \
    -scheme LyricsXPackage-Package -destination platform=macOS \
    -only-testing LyricsFoundationTests/ArtworkFingerprintPriorityInversionProbes
```

`LyricsAppleMusicUITests` is a real probe suite that renders the Apple
Music lyrics engine offscreen through `CARenderer` and asserts its animation
geometry and karaoke colour (no clipping, bounded lift, sweep actually paints
white, no position drift):

```bash
# Policy, translation and UI tests — run these on any change under LyricsPolicies, LyricsTranslation or LyricsUI (<1s)
cd LyricsXPackage && swift test --filter LyricsFoundationTests

# Offscreen probe tests for the Apple Music lyrics engine (~8s, needs a GPU session)
cd LyricsXPackage && swift test --filter LineEmphasisProbes

# Same, dumping every rendered frame as a PNG for eyeballing
APPLE_MUSIC_LYRICS_PROBE_FRAME_DIRECTORY=/tmp/probe-frames swift test --filter LineEmphasisProbes

# Music's per-syllable lift on structured lyrics: a line of short words rises
# syllable by syllable on the soft spring, and only a word Music would swell
# gets the per-glyph schedule. Red on the old per-word lift.
swift test --filter SyllableLiftProbes

# Inline-tag ([tt]) lyrics — Kugou, QQ Music, some NetEase — take the same
# per-segment lift: Kugou's STAY line with its real per-word timing rises on
# the soft spring, never swells or glows, and stays up; a 1.46 s held word
# swells by Music's factor; the fullEmphasis policy keeps the legacy look.
# Red on the old full-emphasis inline path.
swift test --filter InlineTagSyllableLiftProbes

# The sung sweep, Music's way: each visual row's gradient travels at constant
# speed to the end of each syllable as it starts, measured on the glyphs and a
# tenth of a second early (animationHeadstart), waits in gaps, and lights the
# row once its last syllable ends; it stops where the paused time has it when
# playback pauses; the syllable lift takes the same head start.
# Headless (no window, <1s), so run them on any change to the sweep, to
# SyllableSweepPlan or to when syllables lift. Red on the old character-share
# sweep, which AppleMusicLyricsSweepVariant=characterFraction still selects.
swift test --filter "SyllableSweepPlanTests|SyllableSweepEngineTests|SyllableLiftHeadstartTests"

# A selected line laid out again mid-play (every step of a window resize
# rebuilds every row for its new width) comes back as the last frame left it:
# the sweep in place, sung syllables still up, nothing springing again.
# Headless (<1s). Red on the old rebuild, which drew the line unsung and at
# rest until the next frame, so it flickered while the window was resized.
swift test --filter SelectedLineRebuildTests

# Wrapped rows on screen: a two-row lyric mounted in a window (inside the real
# container and on its own), each visual row projected into the window's root
# layer. Red whenever the content layer's effective orientation comes out y-up.
swift test --filter WrappedRowOrderProbes

# A real Apple Music line (structured timing plus a translation) through the
# whole SyncedLyricsLineView: the translation must not change the glyph
# motion, and sung glyphs must stay lifted until the line resets.
# APPLE_MUSIC_LYRICS_TRACE_DIRECTORY writes the per-glyph tracks as TSV (this
# suite and the ripple probe above). The probe suites sample real time, so run
# them one at a time or pass --no-parallel — two of them side by side contend
# for the main thread and the 0.5 pt trace comparison starts to jitter.
swift test --filter TranslatedLineEmphasisProbes

# Feed real downloaded .lrcx files (from ~/Music/LyricsX) through the whole
# panel: parse → layout → container rows → publisher-injected view controller.
# Skips itself when no library exists; APPLE_MUSIC_LYRICS_FIXTURE_DIRECTORY
# points it elsewhere, APPLE_MUSIC_LYRICS_FIXTURE_SWEEP_LIMIT (default 40)
# widens the sweep to the whole library.
swift test --filter LyricsLibraryFixtureProbes

# The line-change scroll: asserts the clip travels on a real CASpringAnimation
# with Music's own mass/stiffness/damping, rather than being stepped by hand
# from the display link, and that re-anchoring a clip already at rest moves
# nothing. Offscreen and synthetic — no recording, no player. (This suite was
# called ScrollSpringProbes until 8445f2e; that filter now matches nothing.)
swift test --filter LineTransitionProbes

# The panel's scrubber (UIFoundation's PlaybackSlider): every point on the bar
# reaches the slider and the time labels stay inert, asserted on the window's
# hit test (built with the macOS 27 SDK, the slider tracks the mouse through
# gesture recognizers); a press seeks once, on release, a pressed bar ignores
# playback, and the arrow keys seek at once. Run on any change to
# PlaybackProgressView or to the views around it.
swift test --filter PlaybackScrubberProbes

# The rules the panel copies from Music on macOS 27.2: the font steps and line
# spacing, which songs' words may swell (untagged Chinese and Japanese songs
# never do), and that a line sliding under a resting pointer is not lit.
# Headless except LineInteractionProbes, which opens windows. Run on any change
# to NowPlayingLyricsLayoutPolicy, SongLanguagePolicy or LinePointerTracker;
# LyricsLibraryFixtureProbes checks the language rule on real files.
swift test --filter "NowPlayingLyricsLayoutPolicyTests|SongLanguagePolicyTests|LinePointerTrackerTests|LineInteractionProbes"

# Dragging the panel window: a press in the strip the title bar and toolbar
# cover leaves the move to the window server, which drags the window from
# there by itself, and still pauses the backdrop; anywhere else the panel
# moves the window with the pointer. Headless (<1s). Red on the old drag,
# which also moved the window from the title bar and fought the window server
# over it, so the window jittered. Run on any change to DraggablePanelView or
# to the panel window's title bar or toolbar.
swift test --filter PanelWindowDragTests

# When the panel's display link and chrome timer tick: full rate only while
# playback plays lyrics in a window on screen, one frame per change while
# paused, nothing while hidden, occluded, minimized or without lyrics. Plus
# the panel dropping the previous song's rows when its lyrics go away. Run on
# any change to what starts or stops either driver.
swift test --filter "LyricsDisplayLinkPolicyTests|PanelLyricsRemovalProbes"

# The panel backdrop: Music 26's Now Playing pipeline (`mediaCoreUI26`, the
# default) and the MiniPlayer pipeline kept as `legacyTSL`. Real offscreen
# Metal rendering read back pixel by pixel, plus the uniform layout, mesh
# tables and orientation table, and the rendering policy (the backdrop only
# animates while playback plays over a real cover). LYRICSX_BACKDROP_PREVIEW_DIRECTORY
# dumps the full-frame test's PNGs.
swift test --filter "NowPlayingBackdrop|ArtworkBackdrop|ArtworkGradient|ArtworkRendering"
```

The desktop lyrics (`KaraokeLyricsView`, `KaraokeLabel`, their controller) live
in the app target, out of reach of the package tests; only which parts of a
line get Japanese annotations and how furigana spreads over kanji are pure
functions in `LyricsPolicies` (`JapaneseAnnotationTests`). After changing
their layout, mouse handling or karaoke highlight, check by hand: among others,
that the box stays centred while lines change with dragging on — a recording of
the box, counted by `Scripts/count-desktop-lyrics-box-jumps.py`. The steps, and
why the view must never use cursor rects (with dragging on, they made the box
jump at every line change), are in `Documentations/Internal/DesktopLyrics.md`.

Lyrics translation — the engine choice, System Translation's downloaded
languages, and AI translation's setup, privacy behavior, request limits, and
retry semantics — is documented in
[Documentations/LyricsTranslation.md](Documentations/LyricsTranslation.md).
`SystemLyricsTranslatorProbes` (in `LyricsFoundationTests`) runs System
Translation against the real Translation framework; each probe covers one
state of the Mac's downloaded languages and skips itself in any other, so
which of them ran is in the test output. On macOS 27 the English line of a
Japanese song comes back untranslated, which the mixed-language probe records
as a known issue; it fails, on purpose, once a release translates it again.

`MenuBarLyricsTests` guards the menu bar lyric line (`MenuBarMarqueeLabel`,
which replaced MarqueeLabel's `NSTextField` on macOS 26+ and renders through
pure `CALayer` sublayers without per-frame `NSView` redraws) alongside the
headless unit tests `MenuBarMarqueeLabelLayerTests` and
`MenuBarLyricsContentViewTests` in `LyricsFoundationTests`. Run them on any
change to that view or to what sits in the lyrics status item; the reasons
are in `Documentations/Internal/MenuBarLyricsRendering.md`:

```bash
# Fast headless guards (<1 s): pure CALayer updates never invalidate NSView
# display on per-frame ticks; MenuBarLyricsContentView removes hidden control
# buttons from the view hierarchy and passes non-button clicks through.
swift test --filter "MenuBarMarqueeLabelLayerTests|MenuBarLyricsContentViewTests"

# Real fixed-length NSStatusItem + MenuBarLyricsContentView probe (~2 s):
# verifies positive statusItem.length (183 / 269) sizes the flipped
# NSStatusBarButton without writing button.frame, clicks pass through on the
# lyrics area and hit mounted playback buttons, and repeated idempotent layout
# refreshes plus karaoke ticks trigger zero view redraws.
swift test --filter StatusItemFixedLengthProbes

# Pixel parity with MarqueeLabel's text field, snapshotted the way the menu
# bar's replicants are, offscreen inside the probe host app (~5 s). Nothing in
# MenuBarLyricsTests touches AppKit in the test process itself: a test process
# that opens windows behaves unlike an app (its text field does not clip an
# overhanging emoji), and on macOS 27.2 one launched from a terminal leaves a
# Dock icon behind per run.
swift test --filter StatusItemTextParityProbes

# Real status items: these wrap StatusItemProbeHost in a throwaway .app,
# launch it through Launch Services and put a test item in the menu bar for a
# few seconds per launch (~105 s in all). Anything less than a bundled,
# LS-launched app silently gets the old in-process window and reproduces
# nothing. Idle: the line must stop drawing once settled. Scroll: it must move
# as often and in steps as fine as MarqueeLabel's animation, trigger zero
# view-level redraws per move (both alone and beside playback buttons), and
# use less CPU.
swift test --filter "StatusItemIdleRedrawProbes|StatusItemScrollCostProbes"

# The Menu Bar page's karaoke progress (menuBarKaraokeProgressEnabled, macOS 26+), in
# the probe host offscreen (~1 s): a line with progress is the accent-coloured
# drawing up to one pixel edge and the plain one after it, an unsung line is
# the plain line pixel for pixel, the measured characters sit on the drawn ink,
# the progress stops while paused, right-to-left lines show none, which
# filled from the left ran backwards, and a custom colour (the Menu Bar page's colour
# picker) draws red ink and goes back to the accent drawing pixel for pixel. The cost probe sings a line in a real
# status item (~15 s): one-device-pixel steps, never above the 60 fps cap, and
# zero per-frame view-level redraws (CPU is printed only). KaraokeLineTimingTests
# in LyricsFoundationTests cover how much of a line its inline time tags say is sung.
swift test --filter "StatusItemKaraokeProbes|StatusItemKaraokeCostProbes"

# The line renders in a real status item without CoreGraphics logging an error
# (~5 s): the host reads its own log back, checks that settle ran updateLayer(),
# karaoke progress moved, and zero view-level redraws fired during animation.
# Red on the old draw, which asked every context for `colorSpace`
# (CGBitmapContextGetColorSpace) and logged "invalid context" for each
# display-list draw, hundreds a second while the karaoke progress moved.
swift test --filter StatusItemDrawingErrorProbes
```

The same suite guards the status menu's lyrics offset row, a custom view
(`TitleAlignedMenuItemView`) that measures where the open menu starts its
titles and moves its label there, because AppKit has no API for that place and
macOS 27 moved it. Run this on any change to that view, to its storyboard
wiring, or on a new macOS release; why it measures, and the AppKit layout
behind its fallback table, are in
`Documentations/Internal/StatusMenuTitleAlignment.md`:

```bash
# Opens a real menu four times inside the probe host — with and without a
# state column, measured and from the fallback table — and compares where the
# row's text and the titles' texts start, from each text field's laid-out
# frame and its own rendering (~5 s; a menu flashes on screen each time).
# Red on macOS 27 for the old fixed 24 pt inset.
swift test --filter StatusMenuTitleAlignmentProbes
```

The Search Lyrics panel's stacked layout puts its search fields in the
toolbar, where from macOS 26 the toolbar makes them large and draws nothing
around them. Run this on any change to `LyricsSearchPanelSearchField` or to
the stacked toolbar; the reasons are in
`Documentations/Internal/SearchLyricsPanel.md`:

```bash
# The fields in a real window's toolbar inside the probe host (~2 s; a
# window flashes on screen): each keeps its note or person symbol, red on the
# old fields, which showed the magnifying glass; from macOS 26 each sits in a
# search item, on the toolbar's glass.
swift test --filter ToolbarSearchFieldProbes
```

`LyricsWidgetSharedTests` covers the desktop widget's shared code. Its
`WidgetLyricsLayoutPolicyTests` pin down which lyric lines the large and
extra-large widgets show — whole lines that fit the space between the header
and the playback controls, highlighted line centred — so run them on any change
to the widget's lyrics area (<1s). Why the widget fits lines to the space
instead of showing a fixed count is in `Documentations/Internal/DesktopWidget.md`:

```bash
cd LyricsXPackage && swift test --filter WidgetLyricsLayoutPolicyTests
```

Its `WidgetReloadPolicyTests` pin down when the app asks WidgetKit to reload
the widget. WidgetKit runs one app-requested reload every five seconds and
holds the rest, so a track change — a burst of changes over about two seconds
— has to reload once, after its lyrics arrive. Run them on any change to
`WidgetReloadCoordinator` or `LyricsWidgetBridge` (<1s):

```bash
cd LyricsXPackage && swift test --filter WidgetReloadPolicyTests
```

Its `WidgetTimelinePolicyTests` pin down which lines one widget timeline holds
and when it asks for the next: `chronod` refreshes no sooner than 60 s after a
timeline was made, whatever date it asks for, and the next one shows 64–67 s
after, so the window has to reach past that or the lines in between come 2–3 s
late, once a minute. They also pin down how a line lands on its time:
NotificationCenter switches entries on whole seconds only, so the entry picks
the second and an animation delay covers the fraction. Run them on any change
to `WidgetTimelinePolicy` or `LyricsTimelineProvider` (<1s):

```bash
cd LyricsXPackage && swift test --filter WidgetTimelinePolicyTests
```

Its `WidgetExtensionProcessPolicyTests` pin down which running widget
extension processes the app ends at launch. Sparkle installs an update after
the app quits and leaves the widget extension running the old, deleted files,
so on macOS 26 the widgets keep the old code until logout — and went black
when the old code met rc.1's configuration. Run them on any change to
`StaleWidgetExtensionTerminator` (<1s); how to try the terminator itself is in
`Documentations/Internal/DesktopWidget.md`:

```bash
cd LyricsXPackage && swift test --filter WidgetExtensionProcessPolicyTests
```

Its `WidgetCoverArtworkTests` and `WidgetCoverEncodingProbes` pin down the
cover file the app writes for the widget: a 400-pixel JPEG drawn on the CPU,
prepared once per track rather than on every lyric line. The probe reads the
process's GPU memory (`ledger_tag_graphics_footprint`) around one cover and is
red on the old `NSImage.lockFocus` path, whose extended-range bitmap sent
ImageIO's JPEG encoder through its Metal HDR converter (398 MiB for one
cover). Run them on any change to `WidgetCoverArtwork` or `LyricsWidgetBridge` (<1s):

```bash
cd LyricsXPackage && swift test --filter "WidgetCoverArtworkTests|WidgetCoverEncodingProbes"
```

The widget is a `StaticConfiguration` on purpose: anything it can show two
ways follows an app setting passed in its snapshot, because each widget the
user edits forms a configuration of its own and puts the others five seconds
behind. Checking a change to what the widget declares — configuration,
supported families, name — on the desktop needs a temporarily higher
`CURRENT_PROJECT_VERSION` in `Config/Version.xcconfig` (revert it, never commit it): `chronod`
caches widget descriptors by version, and a Debug build's never changes.
`Documentations/Internal/DesktopWidget.md` has both.

`LyricsQuickLookTests` covers the Quick Look preview of `.lrcx` files: what a
file turns into (tags, times, which translation, gaps, untimed text, older text
encodings), the page made of it (read back as XML), and the extension's
plists, entitlements and place in the Xcode project, where a mistake still
compiles and the preview just never appears. Run it on any change to
`LyricsQuickLook`, to `LyricsXQuickLook/` or to the lyrics type the app exports
(<1s); how to see the preview itself is in
`Documentations/Internal/QuickLookPreview.md`:

```bash
cd LyricsXPackage && swift test --filter LyricsQuickLookTests
```

`LyricsSettingsTests` covers `LyricsSettings`: that every field's default is
what `UserDefaults` gave the app before the move (against a frozen copy of the
old `UserDefaults.plist` in `Tests/LyricsSettingsTests/Fixtures/`), the table
of old key names the migration goes through, the migration and what it does
with a file it cannot read, the snapshot and its publishers, and that no moved
key is declared or registered in the app again. It also holds the rules behind
the settings window's pages, one suite per rule (`PreferredPlayerPolicyTests`,
`ShortcutConflictPolicyTests`, `FilterKeywordListTests`,
`GeneralSettingsPageTests`, `MenuBarKaraokeProgressPolicyTests`,
`ArchivedColorBindingTests` and the rest), the window style and the
mapping between the two styles' pages (`SettingsWindowStyleTests`), and guards that read the
repository as text through `ApplicationSource`, whose `text(of:)` leaves every
Swift file's comments out and whose brace counting skips comments and string
literals (`ApplicationSourceTests`): `SettingsLocalizationTests` (every
string under `LyricsX/Settings/` is an English-source key of
`Localizable.xcstrings` with simplified and traditional Chinese, and every
locale the old window's translations were carried over in is still there, key
by key, against `Fixtures/SettingsTranslationLocales.json`; only presence is
checked, so a translation can still be corrected; re-recording with
`LYRICSX_RECORD_SETTINGS_TRANSLATION_LOCALES=1` rewrites the whole fixture, so
read its diff before committing — a removed line is a lost translation;
the classic style's own strings are checked against
`Fixtures/ClassicOnlyTranslationLocales.json`, frozen from the old window and
never re-recorded),
`OldSettingsWindowRemovalTests` (no storyboard, view controller, bindings proxy
or image of the old window comes back), `SettingsSubscriptionTests` (the status
menu's two switches, the desktop lyrics, the lyrics window and the Touch Bar
follow the snapshot), `SettingsTextFieldStoringTests` (each text field on a
page stores on Return, on focus loss, when the page goes away and when the
window closes; and the window tells its pages when it is shown again),
`SettingsWindowToggleTests` (the global shortcut never closes the window while
a sheet is open on it) and `SettingsPageModelStartTests` (neither a page
model's initializers nor its stored properties' default values do work: the
page starts it when it appears), `SettingsWindowStyleSourceTests` (`AppDelegate`
rebuilds the window when the style changes; `bothStylesShowTheSameSettings`:
the sidebar pages and the classic panes show the same settings) and one
`Classic<Name>SettingsPaneTests` per classic pane. Headless and
under a second; run it on any change to the settings layer, to anything under
`LyricsX/Settings/`, to a settings string, or to `RuntimeDefaultsKeys.swift` / `Global.swift` keys. It
needs the sibling checkouts, because the dependencies it brings are resolved
against them:

```bash
cd LyricsXPackage && LYRICSX_USE_LOCAL_DEPENDENCY=1 swift test --filter LyricsSettingsTests
```

`LyricsAppCoreTests` tests the headless runtime coordinators extracted from the
app target — `LyricsProviderCoordinator`, `LyricsLineSynchronizer`,
`LyricsSearchCoordinator`, `LyricsTranslationCoordinator`,
`LyricsLibraryRepository`, `MusicLyricsWriter`, `TrackLyricsOffsetCoordinator`,
`LyricsSearchRejections`, `UserDefaultsMigrator`, `PlaybackPositionRecordStore`, `Lyrics.filtrate()` and
`Lyrics.persist()` — without launching the app (<1s). The offset suites save and
reload real files in a temporary folder and stand a fake song in for Music, as do
`LyricsEditedElsewhereTests` (a save never overwrites what the user changed in
the file, in TextEdit say), `TrackRecordsWithoutArtistTests` (hand picks,
offsets and rejections stored up to 1.12.0, when the identifier of a QQ Music
track did not name its artist, last without reaching another artist's song of
the same title and album) and `MusicLyricsWriterTrackChangeTests` (Music moving
on between the check and the write); what they cannot cover, a
real song in Music, is the manual list in
`Documentations/Internal/MusicLyricsWriting.md`:

```bash
cd LyricsXPackage && LYRICSX_USE_LOCAL_DEPENDENCY=1 swift test --filter LyricsAppCoreTests
```

Its `LyricsPlaybackLaunchTests` resolve the live dependencies as the app does
at launch, each in a process of its own that counts as hung after ten seconds:
that resolving and starting `LyricsPlaybackCoordinator` never deadlocks, that
no live value waits for `DispatchQueue.lyricsDisplay` while it is created, that
the lyrics sources are installed before the song playing at launch is searched
for, and that this song's embedded lyrics are read off the main thread.
Red on the old initializer, which subscribed to the player and handled the
current track while swift-dependencies held its lock, so the app hung before
its menu bar item appeared. Run them on any change to that initializer, to
`start()` or to a live value in `LyricsAppRuntime.swift`.

```bash
# Migrate a real installation's preferences and compare every moved key with
# what went in, then load the same domain the way a launch does
# (SettingsAccess.load into a Settings.json of the probe's own) and compare
# them again in the model, the snapshot and the file: export a domain first
# (the Debug build's here). Both probes skip themselves when the variable is
# unset.
defaults export dev.JH.LyricsX /tmp/settings-domain.plist
cd LyricsXPackage && LYRICSX_USE_LOCAL_DEPENDENCY=1 \
    LYRICSX_SETTINGS_MIGRATION_DOMAIN=/tmp/settings-domain.plist \
    swift test --filter "LyricsSettingsTests.realDefaults"
```

`LyricsWidgetShared`'s `WidgetDataStoreTests` has a pre-existing parallel-execution race (two tests share one store file), so a bare `swift test` may show its failures — they are unrelated to the panel probes.

Standalone `swift build` / `swift test` in `LyricsXPackage/` resolves `LyricsKit`/`MusicPlayer` from their pinned remote tags by default; set `LYRICSX_USE_LOCAL_DEPENDENCY=1` to use the sibling checkouts instead. The `LyricsXPackage/Package.resolved` it writes is gitignored — the canonical pins live in the Xcode project.

## Linting & Formatting

```bash
# SwiftFormat (configured in .swiftformat, 4-space indent, LF line breaks)
swiftformat .
```

SwiftLint is **not** part of this project any more: `.swiftlint.yml` and the
`SwiftLint` aggregate target were both removed in `2adf685`. Running `swiftlint`
by hand still works but falls back to its built-in defaults (e.g. `line_length`
120), which do not reflect this codebase's conventions — treat its output as
advisory, not as a gate. The build is the gate.

## Release Workflow

A LyricsX release is triggered by pushing a `v*` tag (e.g. `v1.9.0-beta.7`),
which fires `.github/workflows/release.yml`. The workflow runs
[AppRelease](https://github.com/Mx-Iris/AppRelease), the release engine the
maintainer's apps share, at the version `Release.zsh` pins; what LyricsX adds
to it is under "How a release runs" below. `Release.zsh` sets
`LYRICSX_USE_LOCAL_DEPENDENCY=0`, so a release resolves the three sibling
packages from their **published tags**, not from local checkouts.

All three are pinned to an **exact version**: `LyricsXPackage/Package.swift`
carries `exact: "2.0.1"` for LyricsKit and `exact: "1.13.0"` for MusicPlayer,
and MusicPlayer's own `Package.swift` carries `exact: "0.1.9"` for
mediaremote-adapter. So nothing moves underneath a release — a dependency
changes only when someone edits one of those strings, which puts every
dependency change in `git log`. They used to be `branch:` requirements, where
a push to the upstream branch silently changed what the next resolve pulled
and left only a bare SHA in `Package.resolved` to show for it.

**There is therefore no "audit for stale tags" step any more.** Picking up new
dependency work is deliberate, and goes in this order, because MusicPlayer
depends on mediaremote-adapter and LyricsX depends on both LyricsKit and
MusicPlayer:

1. **mediaremote-adapter** (`MxIris-LyricsX-Project/mediaremote-adapter`)
   — default branch `master`; its tags carry **no** `v` prefix (`0.1.8`).
2. **LyricsKit** (`MxIris-LyricsX-Project/LyricsKit`) — LyricsX tracks its
   `develop`, which runs ahead of `main`; tag from `develop`.
3. **MusicPlayer** (`MxIris-LyricsX-Project/MusicPlayer`) — LyricsX tracks its
   `develop`. Note `master` and `develop` have **deliberately** diverged on the
   LXMusicPlayer state-comparison tolerance (`master` restored 1.5s in
   `ced0ac7`, `develop` chose 0.5s in `e85e8af` and argues the case in its
   commit message). `develop`'s 0.5s is what ships; this is not a fork to
   reconcile before releasing.

For each repo whose new work you want to ship:

1. Decide the next version (minor bump for additive product/API, patch for
   bug fix only, major for breaking changes). These libraries release under
   **plain version numbers — no `-beta.N` suffix**, unlike LyricsX itself.
2. `git tag -a vX.Y.Z <commit> -m "X.Y.Z"` and `git push origin vX.Y.Z`.
3. Update the matching `exact:` string — in `LyricsXPackage/Package.swift` for
   LyricsKit and MusicPlayer, or in MusicPlayer's own `Package.swift` for
   mediaremote-adapter (which then needs a new MusicPlayer tag of its own).

Then in **this** repo:

4. Run `xcodebuild -project LyricsX.xcodeproj -scheme LyricsX
   -resolvePackageDependencies` to refresh
   `LyricsX.xcodeproj/.../Package.resolved`.
5. **Read the `Package.resolved` diff before committing.** A full resolve also
   advances every *other* dependency whose `from:` range allows it — the
   pinning commit itself picked up an unrelated `swift-async-algorithms`
   1.1.4 → 1.1.5 that had to be reverted by hand. Revert anything you did not
   intend to ship; a release should not carry dependency movement nobody asked
   for.
6. Commit the updated `Package.resolved` and `Package.swift`.
7. Set `MARKETING_VERSION` in `Config/Version.xcconfig` to the new
   version's base (`X.Y.Z`, without any `-beta.N` / `-rc.N` suffix) if it
   differs from what's committed; every target's Info.plist reads it.
   **The build number needs no change** — AppRelease encodes it from the
   tag (see `Documentations/BuildNumberScheme.md`) and passes it to the
   archive, so `CURRENT_PROJECT_VERSION` there is only what a build made in
   Xcode carries.
8. Add `ReleaseNotes/<version>_en.md` and `ReleaseNotes/<version>_zh.md`,
   following the conventions below.
9. Push the branch, then tag and push `v<version>` to trigger the
   release workflow. Before the first tag of a new version, a build-only
   run is a cheap check of the signing secrets and the archive: run the
   workflow by hand on the branch without a tag
   (`gh workflow run release.yml --ref develop`). It archives, signs and
   notarizes, keeps the zip as an artifact and publishes nothing. It fails
   once `v<MARKETING_VERSION>` is tagged on another commit, so do it after
   step 7.

### How a release runs

`Release.zsh` describes LyricsX to AppRelease, whose README explains every
setting; its five stages (`target → archive → export → notary → product`)
each check their own result and stop the release otherwise. What is
particular to LyricsX:

- The project's version stays numeric and a prerelease adds its suffix to
  the tag only (`release_version_tag_match=base`); the build number is
  encoded from the whole tag (`semantic-version-encoding`).
- Release signs every target by hand against its Developer ID profile
  (`Config/*/*-Release.xcconfig`), and `ExportOptions.plist` names the same
  profiles. `LyricsXQuickLook` has none: its entitlements need no profile, and
  one that does would need a profile in all three places, `release.yml`
  included. Do not add signing settings to `release_archive_arguments`:
  overriding them on the command line leaks into the SwiftPM dependency
  targets, which fail with "conflicting provisioning settings".
- The hooks: `release_preflight` stops a release without both notes files
  before anything is built; `release_verify_export` checks that the app's
  and the helper's profiles authorize App Groups (1.8.6 shipped without);
  `release_after_product` uploads the dSYMs as
  `LyricsX_<version>+<build>.dSYMs.zip`; `release_deploy_appcast` puts the
  release into both Sparkle feeds — the organization site's `appcast.xml`,
  which 1.9.0 and later read, and `appcast.xml` on this repository's
  `master`, which 1.8.x reads.
- The feeds take only the new item, spliced in by
  `Scripts/insert-appcast-item.py` from what Sparkle's `generate_appcast`
  wrote, so their older items stay byte for byte. A Sparkle key that does
  not match the app's `SUPublicEDKey` leaves the item unsigned and stops the
  release there, before either feed changes. Run
  `python3 -m unittest discover -s Scripts/Tests` after any change to that
  script.
- Secrets: the Developer ID certificate, the notary key and the Sparkle key
  are organization secrets shared with the maintainer's other apps; the
  three `LYRICSX_*_DEVID_PROFILE_BASE64` profiles and `PAGES_MIRROR_TOKEN`,
  which pushes the organization site, belong to this repository. Git gets
  the tokens that push the feeds as a header in its environment, never in a
  URL: git writes a clone's URL into its `.git/config`, and the self-hosted
  machine keeps the clones. `Scripts/Tests/test_deploy_feed.py` holds that.
- GitHub's `xcode-27` image can run out of machines: the job is cancelled
  after 15 minutes with no step run, and its annotation says it "was not
  acquired by Runner". Run it by hand on the maintainer's MacBook Pro
  instead, registered to this repository as a self-hosted runner: the same
  command with `-f runner=self-hosted`, plus `-f tag=v<version>` to publish.
  A pushed tag always asks for GitHub's image, so do not push it first; the
  run creates the tag once everything is built. This repository is public, so
  workflows from every outside contributor's fork must need approval as long
  as that runner is registered.
- Running a release again is safe: the tag and the GitHub Release are
  reused, the zip is replaced, and each feed's item for that version is
  replaced with the new zip's. A failed run uploads its logs as an
  artifact.

### Release notes conventions

- The GitHub Release **title** is the version string with a `v` prefix
  (e.g. `v1.9.0-beta.7`): AppRelease titles every release with its tag.
- The version is shown **only** in the title — neither the English
  nor the Chinese notes file should repeat the version number or
  the project name "LyricsX" anywhere. Refer to the app implicitly
  ("a new switch", "the toggle"), not by name.
- Top-level H1 in each notes file is the language-neutral section
  label only:
  - `ReleaseNotes/<version>_en.md` → `# What's New`
  - `ReleaseNotes/<version>_zh.md` → `# 更新内容`
- Use H2 for grouping inside each file (`## New`, `## 新增`,
  `## Fixes`, `## 修复`, etc.).
- **Do not hard-wrap paragraph text.** Each bullet's body should be
  a single long line — let the renderer (GitHub Releases, the
  Sparkle update window) wrap visually. Only insert a line break
  between separate list items.
- **One sentence per bullet, describing what changed — not why.** The
  reasoning behind a change (what the reverse-engineering turned up,
  what was measured, which approach lost) belongs in the commit, not
  in front of someone deciding whether to install an update. If a
  bullet needs a second sentence, it is usually two bullets or one
  that is over-explaining.
- **Credit contributors from the merged-PR list, not from `git log`.**
  Squash merges here do not put the PR number in the commit subject —
  across the 27 commits in `1.9.0-beta.12` not one mentioned a PR at
  all, and #192 shipped uncredited because the notes were written off
  the commit list. Run `gh pr list --state merged` over the release's
  date range and add an `## Acknowledgements` / `## 致谢` section for
  every author who is not the maintainer.
- **Also credit PRs that were closed but landed another way.** Work
  cherry-picked into a maintainer's PR (#179, landed as #185) or
  rewritten from a PR (#198, as `f0175be`) never shows up under its
  contributor's name in the merged list — #179 shipped in
  `1.9.0-beta.11` uncredited until a follow-up commit 20 minutes after
  the tag. Also run `gh pr list --state closed` over the same range and
  credit every unmerged PR whose closing comment says its work landed.
- `release_compose_notes` in `Release.zsh` concatenates the two notes
  files with a `---` separator, English first, for the GitHub Release.
  The Sparkle update window shows the English file alone.

If the pinned version of a dependency predates a product LyricsX needs — you
updated the `exact:` string but never pushed the tag, or pointed it at an
older release — CI fails in the archive with
`product 'X' required by package 'lyricsxpackage' target 'LyricsPolicies' not found in package 'Y'`
— treat that as the signal to go tag the dependency and correct the pin, not
as a LyricsX-side bug.

## Architecture

### Build System

Hybrid Xcode project + Swift Package Manager. The Xcode project (`LyricsX.xcodeproj`) is the primary build entry point. It integrates `LyricsXPackage/` as a local Swift package, and all third-party dependencies are managed via Xcode's SPM integration (no CocoaPods/Carthage).

#### Build settings live in `Config/*.xcconfig`, not the pbxproj

All build settings are split out of `LyricsX.xcodeproj/project.pbxproj` into a layered set of `.xcconfig` files under `Config/`. The 10 `XCBuildConfiguration` entries in the pbxproj keep empty `buildSettings = { }` blocks and only carry a `baseConfigurationReference` pointing at the corresponding xcconfig. Edit `Config/**/*.xcconfig` to change settings — do not add settings back into the pbxproj.

```
Config/
├── Shared.xcconfig                # cross-target, cross-config base (warnings, SDK, SWIFT_VERSION, code signing, hardened runtime, etc.)
├── Version.xcconfig               # included by Shared: MARKETING_VERSION (raise it per release) and CURRENT_PROJECT_VERSION (2929 outside releases)
├── Shared-Debug.xcconfig          # includes Shared; adds Debug optimization, -DDEBUG, LX_BUNDLE_ID_PREFIX = dev.JH, ...
├── Shared-Release.xcconfig        # includes Shared; adds Release optimization, -DRELEASE, LX_BUNDLE_ID_PREFIX = com.JH, ...
├── Project-Debug.xcconfig         # includes Shared-Debug; project-wide Debug (MACOSX_DEPLOYMENT_TARGET = 14.0, asset symbols)
├── Project-Release.xcconfig       # includes Shared-Release; project-wide Release
├── LyricsX/
│   ├── LyricsX.xcconfig           # main app: Info.plist, app icon, framework search paths, REGISTER_APP_GROUPS, MACOSX_DEPLOYMENT_TARGET = 14.0
│   ├── LyricsX-Debug.xcconfig     # includes LyricsX.xcconfig; entitlements, PRODUCT_BUNDLE_IDENTIFIER = $(LX_BUNDLE_ID_PREFIX).LyricsX, PRODUCT_NAME = LyricsX-Debug
│   └── LyricsX-Release.xcconfig   # includes LyricsX.xcconfig; entitlements, PRODUCT_BUNDLE_IDENTIFIER, PRODUCT_NAME = LyricsX
├── LyricsXHelper/
│   ├── LyricsXHelper.xcconfig
│   ├── LyricsXHelper-Debug.xcconfig
│   └── LyricsXHelper-Release.xcconfig
├── LyricsXWidget/
│   ├── LyricsXWidget.xcconfig     # widget keeps MACOSX_DEPLOYMENT_TARGET = 15.0 separately (independent of project's 14.0)
│   ├── LyricsXWidget-Debug.xcconfig
│   └── LyricsXWidget-Release.xcconfig
└── LyricsXQuickLook/
    ├── LyricsXQuickLook.xcconfig  # Quick Look extension; one entitlements file for both configurations
    ├── LyricsXQuickLook-Debug.xcconfig
    └── LyricsXQuickLook-Release.xcconfig  # Developer ID, no provisioning profile
```

Setting evaluation order (high overrides low): target xcconfig → project xcconfig → Xcode platform defaults. Debug vs Release bundle identifiers are produced via the `$(LX_BUNDLE_ID_PREFIX)` variable defined in `Shared-Debug.xcconfig` / `Shared-Release.xcconfig`; the entitlements files live in `<Target>/Supporting Files/*-Debug.entitlements` and `*-Release.entitlements` (`LyricsXQuickLook` has one for both).

### Targets

| Target | Purpose |
|---|---|
| `LyricsX` | Main macOS app |
| `LyricsXHelper` | LoginItem helper embedded in `Contents/Library/LoginItems/`, watches for music player launch and auto-starts the main app |
| `LyricsXQuickLook` | Quick Look preview extension embedded in `Contents/PlugIns/`, shows `.lrcx` files as laid-out lyrics when Space is pressed in the Finder |

### Core Dependencies (via SPM)

- **LyricsKit** (`MxIris-LyricsX-Project/LyricsKit`, branch: main) — lyrics search/parsing engine
- **MusicPlayer** (`MxIris-LyricsX-Project/MusicPlayer`, branch: master) — music player abstraction layer
- **mediaremote-adapter** (`MxIris-LyricsX-Project/mediaremote-adapter`) — transitive dependency of MusicPlayer; provides the `MediaRemoteAdapter` product used by `SystemMedia` to bridge the private MediaRemote APIs
- **LyricsUtilities** (local package product in `LyricsXPackage/`, Swift 5 language mode) — pure utilities shared across the runtime and UI: `DispatchQueue.lyricsDisplay`, `performOnLyricsDisplayQueue`, Combine helpers (`CXExtensions`), `CAMediaTimingFunction` presets, `Then`, `Observation`, `CFExtension`, and `@_exported import SwiftCF`. Holds no business state or `UserDefaults` references
- **LyricsAppCore** (local package product in `LyricsXPackage/`, Swift 5 language mode) — headless runtime and playback orchestration extracted from the app target: `LyricsAppConfiguration` / `LyricsAppEnvironment` / `LyricsAppRuntime` (configured once in `AppDelegate.applicationDidFinishLaunching` to inject `#if DEBUG` identifiers, OpenCC Chinese conversion, and app termination), `SelectedPlayer`, `RuntimeDefaultsKeys`, lyrics domain extensions (`Lyrics.filtrate()`, `Lyrics.persist()`, priority & metadata helpers), the 8 standalone runtime services under `Services/` (`PlaybackRouteLyricsOffsetController`, `LyricsSourceTokenStore`, `AITranslationService`, `HighResolutionArtworkService`, `ArtworkSimilarityScorer`, `UserDefaultsMigrator`, `StaleWidgetExtensionTerminator`, `WidgetReloadCoordinator`), and `LyricsPlaybackCoordinator` composed from 8 focused coordinators under `Coordinators/` (`LyricsProviderCoordinator`, `LyricsLineSynchronizer`, `LyricsLibraryRepository`, `TrackLyricsOffsetCoordinator`, `MusicLyricsWriter`, `LyricsSearchCoordinator`, `LyricsTranslationCoordinator`, `LyricsWidgetBridge`). Re-exports `Dependencies` and `GenericID`, and exposes `@Dependency(\.lyricsPlayback)`, `@Dependency(\.lyricsProviders)`, `@Dependency(\.playbackRouteOffsets)`, `@Dependency(\.artworkSimilarityScorer)`, and `@Dependency(\.highResolutionArtwork)`
- **LyricsFoundation** (local package product in `LyricsXPackage/`) — facade target that `@_exported import`s `LyricsPolicies`, `LyricsTranslation`, `LyricsUI`, `LyricsKit`, and `FoundationToolbox`. Inside the package, code is split by layer: **`LyricsPolicies`** holds the pure policies, data models, `AudioOutputDevice`, and shared `MusicPlayer`/`LyricsKit` extensions (`PlaybackState.lyricsDisplayTime`, `MusicTrack.resolvedArtwork`, `Lyrics.isUserPicked`); **`LyricsTranslation`** holds the AI and System Translation engines, their settings policies, and the rule for which translation language to show by default (`Lyrics.bestCoveringTranslationLanguage()`, which the Quick Look extension shares); **`LyricsUI`** holds the shared AppKit views and helpers (`MenuBarMarqueeLabel`, `MenuBarLyricsContentView`, `TitleAlignedMenuItemView`, `LyricsSearchPanelSearchField`, `LyricsSearchResultsTable`, `MenuItemSwitch`, window configurations, etc.). Package-internal consumers (`LyricsAppleMusicUI`, `StatusItemProbeSupport`) depend only on the layers they use instead of the facade
- **LyricsAppleMusicUI** (local package product in `LyricsXPackage/`) — the Apple Music-style lyrics panel: CALayer karaoke engine, panel view controller, gradient background. Extracted from the app target so it builds and probe-tests standalone (`swift test --filter LineEmphasisProbes`). Depends on `LyricsPolicies` and `LyricsKit` (not `LyricsTranslation` or `LyricsUI`). All app coupling flows through one injection seam, `AppleMusicLyrics.HostEnvironment` (player, translation policy, lyric time delay), installed by the app-side glue
- **LyricsWidgetShared** (local package product in `LyricsXPackage/`) — shared snapshot models, cover artwork preparation, and layout/reload/process policies used by the app and `LyricsXWidget`
- **LyricsQuickLook** (local package product in `LyricsXPackage/`, Swift 6 language mode) — everything the `LyricsXQuickLook` extension does: `LyricsPreviewDocument` reads a lyrics file (`init(contentsOf:)`) and turns it into the HTML page Quick Look shows (`html`). Depends on `LyricsTranslation` and `LyricsKit` only, so the extension links no music player code. Why it returns HTML and how to check it by hand is in `Documentations/Internal/QuickLookPreview.md`
- **UIFoundation** (`Mx-Iris/UIFoundation`, `from: "0.55.0"`: 0.54.0 brought the settings window's toolbar style, `SettingsConfiguration.Style.toolbar`, which the classic settings window uses, and 0.55.0 lets an untinted `plainSymbol` take the sidebar's tint, which the sidebar pages use for Xcode-style icons) — AppKit widgets and helpers used by the app and by `LyricsAppleMusicUI`, whose scrubber is UIFoundation's `PlaybackSlider`, the settings store (`UIFoundationSettings`: `PersistentSettings`, `SettingsStore`) that `LyricsSettings` is built on, and the settings window (`UIFoundationSettingsUI`). From 0.54.0 the store stops saving after a load it could not read until `resumeSaving()`, which `SettingsAccess.load` calls once the unreadable file is moved aside. UIFoundation requires FrameworkToolbox 0.19.0 or later, so resolving it moves FrameworkToolbox past the `from: "0.14.0"` the package declares. Two traits are on, in both the Xcode project's package reference and `LyricsXPackage/Package.swift`: `Settings`, without which `UIFoundationSettings` is not compiled at all, and `AppleInternal`, which compiles in the private plus-lighter filter that gives the bar Music's colours, and without it the bar silently blends normally, a little darker. Check for `-DAppleInternal` in the build log, and delete the DerivedData of any build made before a trait change — Xcode's incremental build keeps passing the old `-D` flags. The trait also makes AppKit's private headers, which UIFoundation re-exports, visible to the whole app module: a property named like a private AppKit one stops compiling, which is why `ScrollLyricsView` has a `lyricsViewDelegate` rather than a `delegate`. It also embeds FrameworkToolbox's `ObjCRuntimeToolbox.framework` (about 450 KB) in the app. AppKitPlus, which supplied the scrubber before, is no longer a dependency
- **LyricsSettings** (local package product in `LyricsXPackage/`, Swift 6 language mode) — the preferences the settings window and the status menu change: a `PersistentSettings` model, `Settings`, with eight struct branches (`general`, `desktopLyrics`, `lyricsWindow`, `menuBar`, `filter`, `lyricsSources`, `translation`, `lab`; the Apple Music page's fields are in `lyricsSources`, the shortcuts stay in KeyboardShortcuts' own storage), stored in `~/Library/Application Support/<bundle identifier>/Settings.json` (`com.JH.LyricsX` for Release, `dev.JH.LyricsX` for Debug). Main-thread code reaches it through `@Dependency(\.settings)` and is the only code that writes it; code on any other queue reads `@Dependency(\.settingsSnapshot)`, a locked copy refreshed before each write returns, and subscribes through its `publisher(for:)`. The first launch without the file migrates the user's values from `UserDefaults` once (`SettingsAccess.load`, called from `applicationDidFinishLaunching`). The settings window's pages bind to the live model through `@Setting` (UIFoundation's `AppSettings`); the status menu's two switches (`MenuItemSwitch`) and the desktop lyrics, the lyrics window and the Touch Bar follow it through the snapshot's publishers. The pure rules behind the pages live here too, under `Policies/`, with their tests, as do the settings window's style (`SettingsWindowStyle`), the two styles' page ids and the mapping between them. Data tables, running state, old keys kept for a downgrade, the system's language keys and the hidden switches stay in `UserDefaults`, declared in `LyricsXPackage/Sources/LyricsAppCore/Runtime/RuntimeDefaultsKeys.swift` (`LyricsX/Utility/Global.swift` now holds UI identifiers only). It re-exports `Dependencies`, so the app needs no package reference of its own for swift-dependencies; MetaCodable is the other dependency it alone brings. Why it is built this way, and what adding a setting takes, is in `Documentations/Internal/SettingsStorage.md`

### App Internal Structure (`LyricsX/`)

The app uses a **Combine-driven reactive architecture** wired to `LyricsAppCore` via `swift-dependencies`:

- **`Component/`** — App lifecycle and shell wiring: `AppDelegate` (configures `LyricsAppRuntime` with `#if DEBUG` identifiers, OpenCC conversion, and termination callback; runs `UserDefaultsMigrator` and `SettingsAccess.load`; binds status menu, shortcuts, and Sparkle updates), `ChineseConverter+Singleton`, and `HelperLoginItem`, and `AppDelegate+WindowLifecycle` (when the app has a Dock icon, and what it shows when it is launched or opened again). Runtime orchestration, lyrics search, translation coordination (`LyricsTranslationCoordinator` driving `OpenAICompatibleLyricsTranslator` / `SystemLyricsTranslator`), token storage (`LyricsSourceTokenStore`), and artwork services live in `LyricsAppCore`; the settings page's macOS 26 language download prompt (`SystemTranslationLanguageDownloader`) stays in `Settings/`.
- **`AppleMusicLyrics/`** — App-side glue for the `LyricsAppleMusicUI` package target: just `AppleMusicLyricsWindowController`, which owns the panel window (frame autosave, pin button, HUD lifecycle), installs `AppleMusicLyrics.HostEnvironment`, and injects `@Dependency(\.lyricsPlayback)`'s lyrics publishers into the panel. The engine itself lives in `LyricsXPackage/Sources/LyricsAppleMusicUI/`.
- **`Controller/`** — Display controllers: `KaraokeLyricsController` (desktop karaoke overlay), `MenuBarLyricsController` (menu bar text: `MenuBarMarqueeLabel` on macOS 26+, MarqueeLabel before), `TouchBarLyricsController`
- **`LyricsHUD/`** — Floating lyrics panel (`LyricsHUDViewController`)
- **`Settings/`** — The settings window, in SwiftUI on UIFoundation's `SettingsWindowController`, in one of two styles the General page's "Settings window style:" picks (`general.settingsWindowStyle`): the sidebar style (the default), ten pages in `Pages/` written as `SettingsForm` sections, and the classic toolbar style, the old window's six tabs rebuilt in `ClassicPanes/` (`Classic<Name>SettingsPane`, two-column `Grid`s). Both bind through `@Setting(\.branch)` (`typealias Setting<Value> = AppSettings<LyricsSettings.Settings, Value>`) and lay out the same shared controls in `Controls/`, which own every text field, its storing, and the sheets (in `Sheets/`), so a setting added to one style has to be added to the other (`bothStylesShowTheSameSettings` fails otherwise). `LyricsXSettingsWindowController` builds the window in one style (`init(style:)`), activates the app when shown, and opens it on a page through `show(page:)`; `AppDelegate` replaces it with a new one when the style setting changes. The page ids of both styles (`SettingsPageIdentifier`, `ClassicSettingsPaneIdentifier`) and the mapping between them (`SettingsWindowPageMapping`) live in `LyricsSettings`. A page only writes the model: side effects such as rebuilding the lyrics manager or the helper login item come from subscribers to the snapshot. Debug builds take `-LyricsXOpenSettingsPage <id>` (a page id of either style), which opens the window on that page at launch, and `-LyricsXSettingsWindowStyle sidebar|toolbar`, which picks the style of that launch's window without writing the setting, for screenshots. How to write a page, the localization rules and the manual check list are in `Documentations/Internal/SettingsWindow.md`
- **`Search/`** — The Search Lyrics panel, built in code: `SearchLyricsViewController` holds the logic and one set of controls, which `SearchLyricsSplitLayout` (the default: the system sidebar with the search fields and results) or `SearchLyricsStackedLayout` arranges, as the Search Lyrics layout setting on the settings window's Lab page (the `LyricsSearchPanelLayout` key) picks; the panel follows a change at once, a `defaults write` included. Why it is built this way, and what to check by hand after changing it, is in `Documentations/Internal/SearchLyricsPanel.md`
- **`View/`** — Custom views: `KaraokeLabel`, `KaraokeLyricsView`, `ScrollLyricsView` (from a storyboard, or in code through `init(frame:)`)
- **`Utility/`** — App-side UI identifiers (`NSUserInterfaceItemIdentifier` / `NSStoryboard.SceneIdentifier` in `Global.swift`) and `#imageLiteral` / AppKit helpers (`Extension.swift`, `IBInspection.swift`) (runtime `DefaultsKeys`, queues, and Combine utilities moved to `LyricsAppCore` and `LyricsUtilities`)

### Data Flow

1. `MusicPlayers.Selected.shared` publishes current track/playback state
2. `LyricsPlaybackCoordinator` (via `@Dependency(\.lyricsPlayback)`; resolving it only creates it, and `AppDelegate` calls its `start()` at launch) subscribes, delegates automatic search, line sync, translation, track offsets, Music write-back, and widget snapshots to its 8 coordinators in `LyricsAppCore`
3. Found lyrics stored as `@Published var currentLyrics`
4. Display controllers (`KaraokeLyricsController`, `MenuBarLyricsController`, etc.) subscribe to lyrics + playback position to render synchronized output

Lyrics are written (`Lyrics.persist()`) on `DispatchQueue.lyricsDisplay` only:
a write from any other queue races one from there, so Debug builds trap on it.
From the main thread, wrap the change and the write in
`performOnLyricsDisplayQueue { … }`. Why it is an assertion and not a test is in
`Documentations/ReviewDecisions.md`.

Preferences are written on the main thread only, through `@Dependency(\.settings)`;
off the main thread — `DispatchQueue.lyricsDisplay`, `MusicLyricsWriter.scriptingQueue`, an
actor, a plain `Task {}` — read `@Dependency(\.settingsSnapshot)` instead.
`SettingsAccess` traps in Debug builds when reached from another queue, and a
write to the live model from anywhere but the main thread traps in every build.
Free functions that are not main-actor isolated read the snapshot too, even
when they only ever run on the main thread.

Ranking lyrics writes them: `Lyrics.quality` caches its score in `metadata`
the first time it is read, and the lyrics on screen are read on
`DispatchQueue.lyricsDisplay` while candidates are ranked on the main thread
(a Local Lyrics pick crashed this way). Wherever lyrics come in, call
`cacheQualityBeforeDisplay()` before they go on screen or into the candidate
pool. Why, and how to catch a miss with Thread Sanitizer, is in
`Documentations/Internal/LyricsCandidatePool.md`.

### Localization

- Managed via `.xcstrings` (Xcode String Catalogs): `Localizable.xcstrings` for code and the SwiftUI settings pages, `mul.lproj/Main.xcstrings` for `Main.storyboard` (keyed by object ID), `InfoPlist.xcstrings`. There is no sync tool and no translation service; BartyCrouch and Crowdin were removed in 2026-06.
- Settings strings live in `Localizable.xcstrings`, keyed by their English source text; no separate table.
- New or reworded strings get simplified and traditional Chinese only (`zh-Hans`, `zh-Hant`), inserted by hand in `localizedStandardCompare` order: `xcodebuild` does not sync the catalog, and `xcstringstool sync` mislabels entries stale. Do not reword an English string whose meaning does not change — the other locales' translations hang on it. `SettingsLocalizationTests` checks the settings strings.

### Local Development with Dependencies

`LyricsXPackage/Package.swift` supports switching to local checkouts of `LyricsKit` and `MusicPlayer` via `local:` path overrides (disabled by default with `isEnabled: false`). Toggle these when developing against local forks of these libraries.
