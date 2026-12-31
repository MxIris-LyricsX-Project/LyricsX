# AGENTS.md

This file provides guidance to Codex (Codex.ai/code) when working with code in this repository.

## Project Overview

LyricsX is a macOS menu-bar application (`LSUIElement`; it has a Dock icon and a menu bar only while the lyrics panel, the settings or the search panel is open, see `Documentations/Internal/WindowsAndDockIcon.md`) that automatically searches, downloads, and displays synchronized lyrics for the currently playing song. It supports multiple music players and lyrics sources, with desktop karaoke overlay and menu-bar lyrics display. This is a personally maintained fork of `ddddxxx/LyricsX`.

- **Platform**: macOS 14+ only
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

There are no automated tests configured in the Xcode scheme. Automated tests live in `LyricsXPackage` (`LyricsAppCoreTests`, `LyricsFoundationTests`, `LyricsSettingsTests`, `LyricsWidgetSharedTests`, `LyricsAppleMusicUITests`, `MenuBarLyricsTests`, `LyricsQuickLookTests`); see `CLAUDE.md` for filter commands.

## Linting & Formatting

```bash
# SwiftLint (configured in .swiftlint.yml, line_length: 150)
swiftlint

# SwiftFormat (configured in .swiftformat, 4-space indent, LF line breaks)
swiftformat .
```

## Architecture

### Build System

Hybrid Xcode project + Swift Package Manager. The Xcode project (`LyricsX.xcodeproj`) is the primary build entry point. It integrates `LyricsXPackage/` as a local Swift package, and all third-party dependencies are managed via Xcode's SPM integration (no CocoaPods/Carthage).

### Targets

| Target | Purpose |
|---|---|
| `LyricsX` | Main macOS app |
| `LyricsXHelper` | LoginItem helper embedded in `Contents/Library/LoginItems/`, watches for music player launch and auto-starts the main app |
| `LyricsXQuickLook` | Quick Look preview extension embedded in `Contents/PlugIns/`, shows `.lrcx` files as laid-out lyrics |
| `SwiftLint` | Aggregate target for running SwiftLint |

### Core Dependencies (via SPM)

- **LyricsKit** (`MxIris-LyricsX-Project/LyricsKit`, branch: main) — lyrics search/parsing engine
- **MusicPlayer** (`MxIris-LyricsX-Project/MusicPlayer`, branch: master) — music player abstraction layer
- **LyricsUtilities** (local package product in `LyricsXPackage/`, Swift 5) — pure utility layer: `DispatchQueue.lyricsDisplay`, `performOnLyricsDisplayQueue`, Combine helpers (`CXExtensions`), Foundation/AppKit/CF extensions, and re-exported `SwiftCF`
- **LyricsAppCore** (local package product in `LyricsXPackage/`, Swift 5) — headless app runtime and lyrics orchestration: `LyricsAppConfiguration` / `LyricsAppEnvironment` / `LyricsAppRuntime`, `SelectedPlayer`, runtime services (`PlaybackRouteLyricsOffsetController`, `LyricsSourceTokenStore`, `AITranslationService`, `HighResolutionArtworkService`, `ArtworkSimilarityScorer`, `UserDefaultsMigrator`, `StaleWidgetExtensionTerminator`, `WidgetReloadCoordinator`), and `LyricsPlaybackCoordinator` composed from 8 coordinators (`LyricsProviderCoordinator`, `LyricsLineSynchronizer`, `LyricsLibraryRepository`, `TrackLyricsOffsetCoordinator`, `MusicLyricsWriter`, `LyricsSearchCoordinator`, `LyricsTranslationCoordinator`, `LyricsWidgetBridge`), exposed via `swift-dependencies` (`@Dependency(\.lyricsPlayback)`, `@Dependency(\.lyricsProviders)`, etc.)
- **LyricsFoundation** (local package product in `LyricsXPackage/`) — facade target re-exporting `LyricsPolicies`, `LyricsTranslation`, `LyricsUI`, `LyricsKit`, and `FoundationToolbox`
- **LyricsAppleMusicUI** (local package product in `LyricsXPackage/`) — Apple Music-style lyrics panel engine and Metal backdrop
- **LyricsWidgetShared** (local package product in `LyricsXPackage/`) — shared data models and layout/reload policies for the desktop widget
- **LyricsQuickLook** (local package product in `LyricsXPackage/`) — reads a lyrics file and turns it into the HTML page the `LyricsXQuickLook` extension returns; see `Documentations/Internal/QuickLookPreview.md`
- **LyricsSettings** (local package product in `LyricsXPackage/`) — `PersistentSettings`-backed preferences store, snapshot reader, migration, and settings page policies

### App Internal Structure (`LyricsX/`)

The app uses a **Combine-driven reactive architecture** wired to `LyricsAppCore` via `swift-dependencies`:

- **`Component/`** — App lifecycle and shell wiring: `AppDelegate` (configures `LyricsAppRuntime` at launch, binds status menu / shortcuts / updater, coordinates windows), `ChineseConverter+Singleton`, and `HelperLoginItem`, and `AppDelegate+WindowLifecycle` (when the app has a Dock icon, and what it shows when it is launched or opened again)
- **`Controller/`** — Display controllers: `KaraokeLyricsController` (desktop karaoke overlay), `MenuBarLyricsController` (menu bar text), `LocalLyricsMenuController`, `TouchBarLyricsController`
- **`LyricsHUD/`** — Floating lyrics panel (`LyricsHUDViewController`)
- **`Settings/`** — The settings window: SwiftUI pages on UIFoundation's `SettingsWindowController` (`LyricsXSettingsWindowController`), in two styles the user picks — the sidebar's ten pages (`Pages/`) or the old window's six toolbar tabs (`ClassicPanes/`) — that lay out the same shared controls (`Controls/`); a setting added to one style goes into the other too. See `Documentations/Internal/SettingsWindow.md`
- **`View/`** — Custom views: `KaraokeLabel`, `KaraokeLyricsView`, `ScrollLyricsView`
- **`Utility/`** — App-side UI identifiers (`NSUserInterfaceItemIdentifier` / `NSStoryboard.SceneIdentifier` in `Global.swift`) and `#imageLiteral` / AppKit helpers (`Extension.swift`, `IBInspection.swift`)

### Data Flow

1. `MusicPlayers.Selected.shared` publishes current track/playback state
2. `LyricsPlaybackCoordinator` (reached via `@Dependency(\.lyricsPlayback)`; resolving it only creates it, and `AppDelegate` calls its `start()` at launch) subscribes and delegates search, line sync, translation, library lookup, track offsets, Music write-back, and widget bridging to its 8 coordinators
3. Found lyrics are stored as `@Published var currentLyrics`
4. Display controllers (`KaraokeLyricsController`, `MenuBarLyricsController`, etc.) subscribe to lyrics + playback position to render synchronized output

### Localization

- Managed via `.xcstrings` (Xcode String Catalogs); BartyCrouch and Crowdin were removed in 2026-06
- Settings strings live in `Localizable.xcstrings`, keyed by their English source text; new strings get `zh-Hans` and `zh-Hant` only, inserted by hand (see `CLAUDE.md`)

### Local Development with Dependencies

`LyricsXPackage/Package.swift` supports switching to local checkouts of `LyricsKit` and `MusicPlayer` via `local:` path overrides (disabled by default with `isEnabled: false`). Toggle these when developing against local forks of these libraries.
