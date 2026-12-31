import AppKit
import Combine
import LyricsAppCore
import LyricsFoundation
import LyricsSettings
import LyricsUtilities
import MusicPlayer
import OpenCC
import SnapKit
import CoreGraphicsExt

class KaraokeLyricsWindowController: NSWindowController {
    private static let windowFrame = NSWindow.FrameAutosaveName("KaraokeWindow")

    private var lyricsView = KaraokeLyricsView(frame: .zero)

    /// What `handleLyricsDisplay` reads on `DispatchQueue.lyricsDisplay`, and
    /// what the window's own preferences are read and watched through.
    @Dependency(\.settingsSnapshot) private var settingsSnapshot
    @Dependency(\.lyricsPlayback) private var lyricsPlayback
    @Dependency(\.playbackRouteOffsets) private var playbackRouteOffsets

    private var cancelBag = Set<AnyCancellable>()

    init() {
        let window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: true)
        window.backgroundColor = .clear
        window.hasShadow = false
        window.isOpaque = false
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .stationary]
        // Hiding the app hides its windows; the desktop lyrics are none.
        window.canHide = false
        window.setFrameUsingName(KaraokeLyricsWindowController.windowFrame, force: true)
        super.init(window: window)

        window.contentView?.addSubview(lyricsView)

        addObserver()
        makeConstraints()

        updateWindowFrame(animate: false)

        lyricsView.displayLrc("LyricsX")
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            self.lyricsView.displayLrc("")
            self.lyricsPlayback.currentLyricsPublisher
                .signal()
                .receive(on: DispatchQueue.lyricsDisplay)
                .invoke(KaraokeLyricsWindowController.handleLyricsDisplay, weaklyOn: self)
                .store(in: &self.cancelBag)
            self.lyricsPlayback.currentLineIndexPublisher
                .signal()
                .receive(on: DispatchQueue.lyricsDisplay)
                .invoke(KaraokeLyricsWindowController.handleLyricsDisplay, weaklyOn: self)
                .store(in: &self.cancelBag)
            self.lyricsPlayback.publisher(for: \.lyricsOffset)
                .signal()
                .merge(with: self.playbackRouteOffsets.currentRouteOffsetDidChange)
                .receive(on: DispatchQueue.lyricsDisplay)
                .invoke(KaraokeLyricsWindowController.lyricsOffsetChanged, weaklyOn: self)
                .store(in: &self.cancelBag)
            selectedPlayer.playbackStateWillChange
                .receive(on: DispatchQueue.lyricsDisplay)
                .invoke(KaraokeLyricsWindowController.playbackStateChanged, weaklyOn: self)
                .store(in: &self.cancelBag)
            self.displayRefreshPreferenceChanges
                .prepend()
                .receive(on: DispatchQueue.lyricsDisplay)
                .invoke(KaraokeLyricsWindowController.displayPreferencesChanged, weaklyOn: self)
                .store(in: &self.cancelBag)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func addObserver() {
        // Each publisher sends the current value first, then every change, on
        // the main thread, where preferences are written. Assigning retains the
        // view, which the window controller owns anyway.
        settingsSnapshot.colorPublisher(for: \.desktopLyrics.desktopLyricsColor)
            .assign(to: \.textColor, on: lyricsView)
            .store(in: &cancelBag)
        settingsSnapshot.colorPublisher(for: \.desktopLyrics.desktopLyricsProgressColor)
            .assign(to: \.progressColor, on: lyricsView)
            .store(in: &cancelBag)
        settingsSnapshot.colorPublisher(for: \.desktopLyrics.desktopLyricsShadowColor)
            .assign(to: \.shadowColor, on: lyricsView)
            .store(in: &cancelBag)
        settingsSnapshot.colorPublisher(for: \.desktopLyrics.desktopLyricsBackgroundColor)
            .assign(to: \.backgroundColor, on: lyricsView)
            .store(in: &cancelBag)
        settingsSnapshot.publisher(for: \.desktopLyrics.desktopLyricsVerticalMode)
            .assign(to: \.isVertical, on: lyricsView)
            .store(in: &cancelBag)
        settingsSnapshot.publisher(for: \.desktopLyrics.desktopLyricsEnableFurigana)
            .assign(to: \.drawFurigana, on: lyricsView)
            .store(in: &cancelBag)
        settingsSnapshot.publisher(for: \.desktopLyrics.desktopLyricsUseSourceKana)
            .assign(to: \.useSourceFurigana, on: lyricsView)
            .store(in: &cancelBag)
        settingsSnapshot.publisher(for: \.desktopLyrics.desktopLyricsEnableRomajin)
            .assign(to: \.drawRomajin, on: lyricsView)
            .store(in: &cancelBag)
        settingsSnapshot.publisher(for: \.desktopLyrics.desktopLyricsDraggable)
            .assign(to: \.isDraggable, on: lyricsView)
            .store(in: &cancelBag)
        settingsSnapshot.publisher(for: \.desktopLyrics.desktopLyricsEnabled)
            .sink { [unowned self] desktopLyricsEnabled in
                self.window?.contentView?.isHidden = !desktopLyricsEnabled
            }
            .store(in: &cancelBag)

        settingsSnapshot.publisher(for: \.desktopLyrics.disableLyricsWhenSreenShot)
            .sink { [unowned self] disableLyricsWhenSreenShot in
                self.window?.sharingType = disableLyricsWhenSreenShot ? .none : .readOnly
            }
            .store(in: &cancelBag)
        settingsSnapshot.changes(of: \.desktopLyrics.hideLyricsWhenMousePassingBy, \.desktopLyrics.desktopLyricsDraggable)
            .prepend(())
            .sink { [unowned self] in
                let desktopLyricsSettings = self.settingsSnapshot.current.desktopLyrics
                self.lyricsView.shouldHideWithMouse = desktopLyricsSettings.hideLyricsWhenMousePassingBy
                    && !desktopLyricsSettings.desktopLyricsDraggable
            }
            .store(in: &cancelBag)
        settingsSnapshot.changes(
            of: \.desktopLyrics.desktopLyricsFontName,
            \.desktopLyrics.desktopLyricsFontSize,
            \.desktopLyrics.desktopLyricsFontNameFallback
        )
            .prepend(())
            .sink { [unowned self] in
                self.lyricsView.font = self.settingsSnapshot.current.desktopLyrics.desktopLyricsFont
            }
            .store(in: &cancelBag)

        observeNotification(name: NSApplication.didChangeScreenParametersNotification, queue: .main) { [unowned self] _ in
            self.updateWindowFrame(animate: true)
        }
        observeNotification(center: workspaceNC, name: NSWorkspace.activeSpaceDidChangeNotification, queue: .main) { [unowned self] _ in
            self.updateWindowFrame(animate: true)
        }
    }

    private func updateWindowFrame(toScreen: NSScreen? = nil, animate: Bool) {
        let screen = toScreen ?? window?.screen ?? NSScreen.screens[0]
        let fullScreen = screen.isFullScreen || defaults.bool(forKey: "DesktopLyricsIgnoreSafeArea")
        let frame = fullScreen ? screen.frame : screen.visibleFrame
        window?.setFrame(frame, display: false, animate: animate)
        window?.saveFrame(usingName: KaraokeLyricsWindowController.windowFrame)
    }

    // Mirrors the setting subscriptions set above. Their main-thread
    // invalidations can tear down `inlineProgress`, so these preference
    // publishes re-install it after the view's properties settle.
    private var displayRefreshPreferenceChanges: AnyPublisher<Void, Never> {
        settingsSnapshot.changes(
            of: \.desktopLyrics.desktopLyricsEnabled,
            \.desktopLyrics.disableLyricsWhenPaused,
            \.general.preferBilingualLyrics,
            \.translation.preferredLyricsTranslationLanguage,
            \.desktopLyrics.desktopLyricsOneLineMode,
            \.general.chineseConversionIndex,
            \.general.globalLyricsOffset,
            \.desktopLyrics.desktopLyricsVerticalMode,
            \.desktopLyrics.desktopLyricsEnableFurigana,
            \.desktopLyrics.desktopLyricsUseSourceKana,
            \.desktopLyrics.desktopLyricsEnableRomajin,
            \.desktopLyrics.desktopLyricsFontName,
            \.desktopLyrics.desktopLyricsFontSize,
            \.desktopLyrics.desktopLyricsFontNameFallback,
            \.desktopLyrics.desktopLyricsColor,
            \.desktopLyrics.desktopLyricsProgressColor,
            \.desktopLyrics.desktopLyricsShadowColor,
            \.desktopLyrics.desktopLyricsBackgroundColor
        )
    }

    private var hasDisplayedLyrics = false
    private var pendingDisplayPreferenceRefresh = false

    private func playbackStateChanged(_ playbackState: PlaybackState) {
        handleLyricsDisplay(playbackState: playbackState)
    }

    private func lyricsOffsetChanged() {
        handleLyricsDisplay()
    }

    private func displayPreferencesChanged() {
        guard !pendingDisplayPreferenceRefresh else { return }
        pendingDisplayPreferenceRefresh = true

        // The subscriptions above and this one hear of a change in the same
        // turn. Refresh after they have set the view's properties and
        // invalidated KaraokeLabel caches, so the newly installed progress
        // animation is not immediately removed by font/color/layout updates.
        DispatchQueue.main.async { [weak self] in
            DispatchQueue.lyricsDisplay.async { [weak self] in
                guard let self = self else { return }
                self.pendingDisplayPreferenceRefresh = false
                self.handleLyricsDisplay()
            }
        }
    }

    private func clearDisplayedLyricsIfNeeded() {
        guard hasDisplayedLyrics else { return }
        hasDisplayedLyrics = false
        DispatchQueue.main.async {
            self.lyricsView.displayLrc("", secondLine: "")
        }
    }

    @objc private func handleLyricsDisplay() {
        handleLyricsDisplay(playbackState: selectedPlayer.playbackState)
    }

    // Every entry re-installs the progress animation against the
    // incoming `playbackState`. Upstream `setPlayerState:tolerate:`
    // already gates `playbackStateWillChange` against sub-tolerance
    // jitter, so each publish here represents a real event worth
    // re-anchoring (seek, buffer correction, repeat-one wrap, pause /
    // resume). Earlier revisions kept a `DisplayKey`-based skip path
    // with an 80ms wallclock-extrapolation threshold to suppress
    // jitter-induced re-anchors when the upstream tolerance was 0.1s;
    // with the wider gate that is no longer load-bearing.
    private func handleLyricsDisplay(playbackState: PlaybackState) {
        let isPlaying = playbackState.isPlaying
        let currentSettings = settingsSnapshot.current
        guard currentSettings.desktopLyrics.desktopLyricsEnabled,
              !currentSettings.desktopLyrics.disableLyricsWhenPaused || isPlaying,
              let lyrics = lyricsPlayback.currentLyrics,
              let index = lyricsPlayback.currentLineIndex else {
            clearDisplayedLyricsIfNeeded()
            return
        }
        // The lyrics and the line index are read one after the other, and a
        // search result can replace the lyrics on the main thread in between,
        // leaving an index into the previous lyrics. The pair that matches
        // follows at once, so what is on screen stays until then.
        guard lyrics.lines.indices.contains(index) else {
            return
        }

        let trackDuration = selectedPlayer.currentTrack?.duration
        hasDisplayedLyrics = true

        let lrc = lyrics.lines[index]
        let next = lyrics.lines[(index + 1)...].first { $0.enabled }
        let firstLineFurigana = lrc.attachments.furigana

        let languageCode = lyrics.displayTranslationLanguage

        var firstLine = lrc.content
        var secondLine: String
        var secondLineFurigana: LyricsLine.Attachments.RangeAttribute?
        var secondLineIsTranslation = false
        if currentSettings.desktopLyrics.desktopLyricsOneLineMode {
            secondLine = ""
        } else if currentSettings.general.preferBilingualLyrics,
                  let translation = lyrics.displayTranslation(for: lrc) {
            secondLine = translation
            secondLineIsTranslation = true
        } else {
            secondLine = next?.content ?? ""
            secondLineFurigana = next?.attachments.furigana
        }

        if let converter = ChineseConverter.shared {
            if lyrics.metadata.language?.hasPrefix("zh") == true {
                firstLine = converter.convert(firstLine)
                if !secondLineIsTranslation {
                    secondLine = converter.convert(secondLine)
                }
            }
            if languageCode?.hasPrefix("zh") == true {
                secondLine = converter.convert(secondLine)
            }
        }

        // Capture the offset on `lyricsDisplay` so the progress animation
        // below is computed against the same lyrics that produced `lrc`
        // and `index`. Re-reading `lyricsPlayback.currentLyrics`
        // inside the `main.async` block would race with track switching
        // and could mix the old line with the new song's offset.
        let timeDelay = lyrics.adjustedTimeDelay
        DispatchQueue.main.async {
            self.lyricsView.displayLrc(
                firstLine,
                secondLine: secondLine,
                firstLineFurigana: firstLineFurigana,
                secondLineFurigana: secondLineFurigana
            )
            // Build the progress mask only after parent/stack constraints have
            // given a new or reused label its current size.
            self.window?.layoutIfNeeded()
            if let upperTextField = self.lyricsView.displayLine1,
               let timetag = lrc.attachments.timetag {
                // Anchor on the PlaybackState that triggered this render so the
                // animation is not seeded from a stale `selectedPlayer.playbackTime`
                // around repeat-one wrap or track-change boundaries.
                let position = playbackState.lyricsDisplayTime(trackDuration: trackDuration)
                var progress = timetag.tags.map { ($0.time + lrc.position - timeDelay - position, $0.index) }
                // Append a final keyframe at the line's end so the last word
                // fills progressively instead of getting stuck at its begin tag.
                if let duration = timetag.duration, duration > 0 {
                    progress.append((duration + lrc.position - timeDelay - position, lrc.content.count))
                }
                upperTextField.setProgressAnimation(color: self.lyricsView.progressColor, progress: progress)
                if !isPlaying {
                    upperTextField.pauseProgressAnimation()
                }
            } else {
                // `displayLrc` keeps the label when the same text is published
                // again, highlight included. Lyrics switched to a version of
                // this line without inline time tags must not keep the old
                // version's highlight running.
                self.lyricsView.displayLine1?.removeProgressAnimation()
            }
        }
    }

    private func makeConstraints() {
        lyricsView.snp.remakeConstraints { make in
            make.centerX.equalToSuperview().safeMultipliedBy(defaults[.desktopLyricsXPositionFactor] * 2).priority(.low)
            make.centerY.equalToSuperview().safeMultipliedBy(defaults[.desktopLyricsYPositionFactor] * 2).priority(.low)

            make.leading.greaterThanOrEqualToSuperview().priority(.keepWindowSize)
            make.trailing.lessThanOrEqualToSuperview().priority(.keepWindowSize)
            make.top.greaterThanOrEqualToSuperview().priority(.keepWindowSize)
            make.bottom.lessThanOrEqualToSuperview().priority(.keepWindowSize)
        }
    }

    // MARK: Dragging

    private var vecToCenter: CGVector?

    override func mouseDown(with event: NSEvent) {
        guard settingsSnapshot.current.desktopLyrics.desktopLyricsDraggable, let window = window else {
            vecToCenter = nil
            return
        }
        let pointer = window.convertToScreen(CGRect(origin: event.locationInWindow, size: .zero)).origin
        let center = lyricsView.convert(lyricsView.bounds.center, to: nil)
        let centerInScreen = window.convertToScreen(CGRect(origin: center, size: .zero)).origin
        vecToCenter = CGVector(from: pointer, to: centerInScreen)
    }

    override func mouseDragged(with event: NSEvent) {
        guard settingsSnapshot.current.desktopLyrics.desktopLyricsDraggable,
              let vecToCenter = vecToCenter,
              let window = window else {
            return
        }
        let pointer = window.convertToScreen(CGRect(origin: event.locationInWindow, size: .zero)).origin
        let centerInScreen = pointer + vecToCenter
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(centerInScreen) }),
           screen != window.screen {
            updateWindowFrame(toScreen: screen, animate: false)
        }

        // The window can have moved/resized when crossing displays. Use its
        // current coordinates and retain the original pointer-to-center offset.
        let bounds = window.frame
        let center = window.convertFromScreen(CGRect(origin: centerInScreen, size: .zero)).origin

        var xFactor = (center.x / bounds.width).clamped(to: 0 ... 1)
        var yFactor = (1 - center.y / bounds.height).clamped(to: 0 ... 1)
        if abs(center.x - bounds.width / 2) < 8 {
            xFactor = 0.5
        }
        if abs(center.y - bounds.height / 2) < 8 {
            yFactor = 0.5
        }
        defaults[.desktopLyricsXPositionFactor] = xFactor
        defaults[.desktopLyricsYPositionFactor] = yFactor
        makeConstraints()
        window.layoutIfNeeded()
    }

    override func mouseUp(with event: NSEvent) {
        vecToCenter = nil
    }
}

extension NSScreen {
    fileprivate var isFullScreen: Bool {
        guard let primaryScreen = NSScreen.screens.first,
              let windowInfoList = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] else {
            return false
        }
        return !windowInfoList.contains { info in
            guard info[kCGWindowOwnerName as String] as? String == "Window Server",
                  info[kCGWindowName as String] as? String == "Menubar",
                  let boundsDict = info[kCGWindowBounds as String] as? NSDictionary as CFDictionary?,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict) else {
                return false
            }
            // Window Server uses a top-left origin; NSScreen uses a bottom-left origin.
            // Convert around the primary screen, not this screen (which may be offset).
            let screenBounds = CGRect(x: bounds.minX,
                                      y: primaryScreen.frame.maxY - bounds.maxY,
                                      width: bounds.width,
                                      height: bounds.height)
            return frame.contains(screenBounds)
        }
    }
}

extension ConstraintMakerEditable {
    @discardableResult
    fileprivate func safeMultipliedBy(_ amount: ConstraintMultiplierTarget) -> ConstraintMakerEditable {
        var factor = amount.constraintMultiplierTargetValue
        if factor.isZero {
            factor = .leastNonzeroMagnitude
        }
        return multipliedBy(factor)
    }
}

extension ConstraintPriority {
    static let windowSizeStayPut = ConstraintPriority(NSLayoutConstraint.Priority.windowSizeStayPut.rawValue)
    static let keepWindowSize = ConstraintPriority.windowSizeStayPut.advanced(by: -1)
}
