import AppKit
import Combine
import LyricsAppCore
import LyricsFoundation
import LyricsSettings
import LyricsUtilities
import MSDisplayLink
import MusicPlayer
import UIFoundation

@Loggable(subsystem: "com.JH.LyricsX.SearchLyrics", category: "SearchLyricsViewController")
final class SearchLyricsViewController: NSViewController, NSTableViewDelegate, NSTableViewDataSource, NSSearchFieldDelegate, ScrollLyricsViewDelegate {
    var imageCache = NSCache<NSURL, NSImage>()

    @objc dynamic var searchArtist = ""
    @objc dynamic var searchTitle = "" {
        didSet {
            searchButton.isEnabled = !searchTitle.isEmpty
        }
    }

    var lyricsManager: LyricsProvider { lyricsProviders.lyricsManager }
    var searchRequest: LyricsSearchRequest?
    var searchTask: Task<Void, Never>?
    /// The track the current search ran for, which a result the user applies
    /// belongs to even once another track plays.
    private var searchedTrack: MusicTrack?
    private var panelResults = LyricsSearchPanelResults<Lyrics>(trackIdentifier: nil)
    private var searchResult: [Lyrics] { panelResults.results }
    var artworkScoringTasks: [Task<Void, Never>] = []
    var progressObservation: NSKeyValueObservation?

    /// How the panel is arranged; fixed for the controller's lifetime; the
    /// window controller swaps in a new controller for another layout.
    let layout: LyricsSearchPanelLayout
    /// One set of controls, whichever layout arranges them.
    let controls = SearchLyricsPanelControls()

    private var artworkView: SearchResultArtworkView { controls.artworkView }
    private var tableView: NSTableView { controls.resultsTableView }
    private var searchButton: NSButton { controls.searchButton }
    private var progressIndicator: NSProgressIndicator { controls.progressIndicator }
    /// The selected result, laid out by its timing and following playback.
    private var lyricsPreviewView: ScrollLyricsView { controls.lyricsPreviewView }
    private var previewPlaceholderLabel: NSTextField { controls.previewPlaceholderLabel }

    /// The result the preview shows. Selection changes that land on the same
    /// result — ranking moved it to another row — leave the preview alone.
    private var previewedLyrics: Lyrics?
    /// False once the user scrolls the preview by hand; selecting a result or
    /// double-clicking a line turns it back on.
    private var isPreviewTracking = true
    /// Whether a line of the preview is marked as the one playing.
    private var isPreviewShowingProgress = false
    private var previewLineCheck: Cancellable?
    /// Runs while the sung part of the playing line moves, and the window is
    /// on screen to show it.
    private var previewDisplayLink: DisplayLink?
    /// Held while the window is on screen: a closed panel neither follows
    /// the playing track nor wakes up for playback.
    private var visibleWindowObservations: Set<AnyCancellable> = []

    @Dependency(\.settings) private var settings
    @Dependency(\.lyricsPlayback) private var lyricsPlayback
    @Dependency(\.lyricsProviders) private var lyricsProviders
    @Dependency(\.playbackRouteOffsets) private var playbackRouteOffsets
    @Dependency(\.artworkSimilarityScorer) private var artworkSimilarityScorer

    private var previewScrollObservation: AnyCancellable?

    init(layout: LyricsSearchPanelLayout) {
        self.layout = layout
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadView() {
        view = NSView(frame: NSRect(origin: .zero, size: Self.defaultContentSize(for: layout)))
        configureControls()
        switch layout {
        case .split:
            SearchLyricsSplitLayout.install(controls, in: self)
        case .stacked:
            SearchLyricsStackedLayout.install(controls, in: view)
        }
        configurePreview()
        updateResultsSummary()
        updateSelectedResultDetails()
    }

    static func defaultContentSize(for layout: LyricsSearchPanelLayout) -> NSSize {
        switch layout {
        case .split: SearchLyricsSplitLayout.defaultContentSize
        case .stacked: SearchLyricsStackedLayout.defaultContentSize
        }
    }

    static func minimumContentSize(for layout: LyricsSearchPanelLayout) -> NSSize {
        switch layout {
        case .split: SearchLyricsSplitLayout.minimumContentSize
        case .stacked: SearchLyricsStackedLayout.minimumContentSize
        }
    }

    /// The toolbar the panel window shows for this controller's layout.
    func makeToolbar() -> NSToolbar {
        switch layout {
        case .split:
            return SearchLyricsSplitLayout.makeToolbar(for: controls)
        case .stacked:
            let toolbar = SearchLyricsStackedLayout.makeToolbar(for: controls)
            // A search item makes itself its field's delegate; the panel
            // handles the fields' keys.
            controls.titleField.delegate = self
            controls.artistField.delegate = self
            return toolbar
        }
    }

    /// Before the window controller lets this controller go for one of
    /// another layout: the search stops, and the fields stop observing it.
    func tearDown() {
        searchTask?.cancel()
        artworkScoringTasks.forEach { $0.cancel() }
        artworkScoringTasks.removeAll()
        // What `viewDidDisappear` stops too, without counting on it having run.
        visibleWindowObservations.removeAll()
        previewLineCheck?.cancel()
        previewLineCheck = nil
        setPreviewDisplayLinkRunning(false)
        controls.titleField.unbind(.value)
        controls.artistField.unbind(.value)
    }

    private func configureControls() {
        // The same bindings the storyboard made: what is typed reaches
        // `searchTitle` and `searchArtist` as it is typed, and what the panel
        // assigns to them — the playing track's names — shows in the fields.
        controls.titleField.bind(.value, to: self, withKeyPath: #keyPath(searchTitle), options: [.continuouslyUpdatesValue: true])
        controls.artistField.bind(.value, to: self, withKeyPath: #keyPath(searchArtist), options: [.continuouslyUpdatesValue: true])
        controls.titleField.delegate = self
        controls.artistField.delegate = self
        searchButton.target = self
        searchButton.action = #selector(searchAction(_:))
        searchButton.isEnabled = !searchTitle.isEmpty
        controls.applyButton.target = self
        controls.applyButton.action = #selector(useLyricsAction(_:))

        tableView.dataSource = self
        tableView.delegate = self
        tableView.target = self
        tableView.action = #selector(resultClicked(_:))
        tableView.doubleAction = #selector(useLyricsAction(_:))
        // Tab goes from the title field to the artist field to the results,
        // although the fields may sit in the toolbar, outside the content.
        controls.titleField.nextKeyView = controls.artistField
        controls.artistField.nextKeyView = tableView
        tableView.setDraggingSourceOperationMask(.copy, forLocal: false)

        artworkView.image = #imageLiteral(resourceName: "missing_artwork")
    }

    override func viewWillAppear() {
        super.viewWillAppear()
        reloadKeyword()
        observePlaybackWhileVisible()
    }

    override func viewDidDisappear() {
        super.viewDidDisappear()
        visibleWindowObservations.removeAll()
        previewLineCheck?.cancel()
        previewLineCheck = nil
        setPreviewDisplayLinkRunning(false)
    }

    func reloadKeyword() {
        guard let track = selectedPlayer.currentTrack else {
            // As below: a field still being edited would write its text back.
            view.window?.endEditing(for: nil)
            searchTask?.cancel()
            searchedTrack = nil
            panelResults = LyricsSearchPanelResults(trackIdentifier: nil)
            searchArtist = ""
            searchTitle = ""
            artworkView.image = #imageLiteral(resourceName: "missing_artwork")
            reloadResults()
            showSelectedResultInPreview()
            return
        }
        var artist = track.artist ?? ""
        var title = track.title ?? ""
        // Prefer the native-script name a search plugin recovered for this
        // track over the localized title/artist the player reports.
        if case let .info(recoveredTitle, recoveredArtist)? = lyricsPlayback.currentLyrics?.searchPluginTerm {
            title = recoveredTitle
            artist = recoveredArtist
        }
        // Another track under the same name — another version of the song —
        // still needs its own search: the results belong to the track they
        // were found for.
        if (searchArtist, searchTitle) != (artist, title) || panelResults.needsNewSearch(whilePlaying: track.id) {
            // As when the playing track changes: a field still being edited
            // would write what it holds back over the new names.
            view.window?.endEditing(for: nil)
            (searchArtist, searchTitle) = (artist, title)
            search(for: track)
        }
    }

    @IBAction func searchAction(_ sender: Any?) {
        search(for: selectedPlayer.currentTrack)
    }

    /// Runs the search in the title and artist fields for `track`, which the
    /// results then belong to.
    private func search(for track: MusicTrack?) {
        searchTask?.cancel()
        artworkScoringTasks.forEach { $0.cancel() }
        artworkScoringTasks.removeAll()
        progressObservation?.invalidate()
        artworkView.image = #imageLiteral(resourceName: "missing_artwork")

        searchedTrack = track
        panelResults = LyricsSearchPanelResults(trackIdentifier: track?.id)
        let duration = track?.duration ?? 0
        let req = LyricsSearchRequest(searchTerm: .info(title: searchTitle, artist: searchArtist), duration: duration, limit: 8)
        searchRequest = req
        progressIndicator.startAnimation(nil)
        reloadResults()
        showSelectedResultInPreview()
        searchTask = Task { @MainActor in
            do {
                let completion = try await LyricsSearchCompletion.consume(lyricsManager.lyrics(for: req)) { lyrics in
                    lyricsReceived(lyrics: lyrics)
                }
                // Cancelled by the search that replaced it, whose progress
                // the indicator now shows.
                guard completion == .finished else { return }
                progressIndicator.stopAnimation(nil)
            } catch {
                #log(.error, "Lyrics search failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    @IBAction func useLyricsAction(_ sender: Any) {
        guard let lrc = panelResults.selectedResult else {
            return
        }
        switch panelResults.application(whilePlaying: selectedPlayer.currentTrack?.id) {
        case .currentTrack:
            guard let track = selectedPlayer.currentTrack else {
                return
            }
            apply(lrc, to: track)
        case .originalTrackOnly:
            guard let searchedTrack else {
                return
            }
            save(lrc, forTrackNoLongerPlaying: searchedTrack)
        }
    }

    /// Clears an earlier "wrong lyrics" or "don't search this album" verdict:
    /// picking lyrics by hand contradicts it.
    private func clearRejection(of track: MusicTrack) {
        let rejections = LyricsSearchRejections()
        rejections.liftTrack(track)
        rejections.liftAlbum(of: track)
    }

    /// The search ran for a track that has stopped playing since, so the
    /// pick is saved for that track — the next time it plays it gets these
    /// lyrics — and the lyrics on screen, another track's, are left alone.
    private func save(_ lrc: Lyrics, forTrackNoLongerPlaying track: MusicTrack) {
        clearRejection(of: track)
        let didPersist = performOnLyricsDisplayQueue {
            lrc.associateWithTrack(track)
            lrc.markAsUserPicked(origin: .searchPanel)
            lrc.metadata.needsPersist = true
            return lrc.persist(asHandPick: true)
        }
        rememberSelection(of: lrc, for: track, ifPersisted: didPersist)
    }

    /// A pick here is one more hand pick, so the table of hand picks hears
    /// of it like any other — otherwise an entry an earlier pick left there
    /// (from the next-candidate shortcut or the Local Lyrics menu) would bring
    /// that pick back on the next play.
    private func rememberSelection(of lrc: Lyrics, for track: MusicTrack, ifPersisted didPersist: Bool) {
        guard didPersist, let persistedURL = lrc.metadata.localURL else {
            return
        }
        lyricsPlayback.rememberLyricsSelection(.file(persistedURL), for: track)
    }

    private func apply(_ lrc: Lyrics, to track: MusicTrack) {
        clearRejection(of: track)
        // On the lyrics display queue, like every other change to the lyrics
        // on screen: a write from here would race one from there.
        let didPersist = performOnLyricsDisplayQueue {
            lrc.associateWithTrack(track)
            // The panel's Score column has usually scored it already; if not,
            // ranking the pool below would score it after it went on screen.
            lrc.cacheQualityBeforeDisplay()
            // Applying a result from this panel is the clearest statement of intent
            // there is, so the file records that a person chose it — the "ignore
            // saved lyrics" switch skips what LyricsX saved on its own, not this.
            lrc.markAsUserPicked(origin: .searchPanel)
            lyricsPlayback.currentLyrics = lrc
            // Written now rather than at the next track change: the mark is only
            // worth anything once it is on disk, and the choice is already made.
            lrc.metadata.needsPersist = true
            return lrc.persist(asHandPick: true)
        }
        // Hand the whole sorted list over, not just the pick: the
        // next-candidate shortcut should carry on from what the user chose
        // here instead of walking a pool built by the automatic search.
        lyricsPlayback.adoptLyricsCandidates(searchResult, selecting: lrc, for: track)
        rememberSelection(of: lrc, for: track, ifPersisted: didPersist)
        if settings.lab.writeToiTunesAutomatically {
            lyricsPlayback.writeLyricsToMusic(for: track, automatically: true)
        }
    }

    // MARK: - Following the playing track

    private func observePlaybackWhileVisible() {
        visibleWindowObservations.removeAll()
        // `currentTrackWillChange` publishes before the player's
        // `currentTrack` changes, so the track comes from the publisher, and
        // the hop to the main queue lets everything read afterwards see it.
        selectedPlayer.currentTrackWillChange
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] track in
                self?.playingTrackChanged(to: track)
            }
            .store(in: &visibleWindowObservations)
        selectedPlayer.playbackStateWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.refreshPreviewProgress(animated: false)
            }
            .store(in: &visibleWindowObservations)
        // The preview shows the lyrics as applying them would, so it moves
        // with every offset `adjustedTimeDelay` adds up.
        settings.snapshot.changes(of: \.general.globalLyricsOffset)
            .merge(with: playbackRouteOffsets.currentRouteOffsetDidChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in
                self?.refreshPreviewProgress(animated: false)
            }
            .store(in: &visibleWindowObservations)
        // A narrower preview — the window resized, or the split layout's
        // divider dragged — wraps lines anew, which moves the playing line;
        // a covered window stops the sung part, and an uncovered one starts
        // it again.
        lyricsPreviewView.postsFrameChangedNotifications = true
        NotificationCenter.default.publisher(for: NSView.frameDidChangeNotification, object: lyricsPreviewView)
            .merge(with: NotificationCenter.default.publisher(for: NSWindow.didChangeOcclusionStateNotification, object: view.window))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.refreshPreviewProgress(animated: false)
            }
            .store(in: &visibleWindowObservations)
    }

    private func playingTrackChanged(to track: MusicTrack?) {
        guard let track, panelResults.needsNewSearch(whilePlaying: track.id) else {
            // The same track, or nothing playing: the results stay, and the
            // preview follows playback only while their track plays.
            refreshPreviewProgress(animated: false)
            return
        }
        // Whatever is being typed was for the track that stopped; ending the
        // edit first keeps the field editor from writing it back over the
        // new track's name.
        view.window?.endEditing(for: nil)
        // The player's own names: the name a search plugin recovered comes
        // from the lyrics on screen, which may still be the previous track's
        // until the lyrics queue has caught up with the change.
        (searchArtist, searchTitle) = (track.artist ?? "", track.title ?? "")
        search(for: track)
    }

    // MARK: - Preview

    private func configurePreview() {
        lyricsPreviewView.lyricsViewDelegate = self
        lyricsPreviewView.fixedFont = .systemFont(ofSize: NSFont.systemFontSize)
        lyricsPreviewView.textColor = .secondaryLabelColor
        // The playing line stands out in the label colour, and on lyrics with
        // inline time tags the part sung so far is in the accent colour, its
        // edge sweeping through each word as the menu bar's karaoke progress
        // does: the tags can be checked against the song word by word. Lines
        // without tags turn to the accent colour whole.
        lyricsPreviewView.highlightColor = .controlAccentColor
        lyricsPreviewView.karaokeUnsungTextColor = .labelColor
        lyricsPreviewView.setupTextContents(lyrics: nil)
        // The scroll wheel reports only scrolls with momentum; a slow drag on
        // the trackpad starts a live scroll without one.
        previewScrollObservation = NotificationCenter.default
            .publisher(for: NSScrollView.willStartLiveScrollNotification, object: lyricsPreviewView)
            .sink { [weak self] _ in
                self?.isPreviewTracking = false
            }
    }

    /// Puts the selected result in the preview, if it is not there already.
    private func showSelectedResultInPreview() {
        let selectedLyrics = panelResults.selectedResult
        guard selectedLyrics !== previewedLyrics else {
            return
        }
        previewedLyrics = selectedLyrics
        isPreviewTracking = true
        isPreviewShowingProgress = false
        lyricsPreviewView.setupTextContents(lyrics: selectedLyrics)
        previewPlaceholderLabel.isHidden = selectedLyrics != nil
        refreshPreviewProgress(animated: false)
    }

    /// Marks the line playing now and the part of it sung so far, scrolls it
    /// to the middle unless the user scrolled away, and comes back on every
    /// frame while the sung part moves, otherwise when the next line starts
    /// or its sung part starts moving.
    private func refreshPreviewProgress(animated: Bool) {
        previewLineCheck?.cancel()
        previewLineCheck = nil
        var previewMovesEveryFrame = false
        defer { setPreviewDisplayLinkRunning(previewMovesEveryFrame) }
        guard let lyrics = previewedLyrics,
              panelResults.previewFollowsPlayback(whilePlaying: selectedPlayer.currentTrack?.id) else {
            if isPreviewShowingProgress {
                // Laying the lyrics out again is what unmarks the last line.
                isPreviewShowingProgress = false
                lyricsPreviewView.setupTextContents(lyrics: previewedLyrics)
            }
            return
        }
        let playbackState = selectedPlayer.playbackState
        let playbackTime = playbackState.lyricsDisplayTime(trackDuration: selectedPlayer.currentTrack?.duration)
        // The same delay the lyrics would get once applied: their own offset,
        // the global one, and the one for this player and output device.
        let position = playbackTime + lyrics.adjustedTimeDelay
        let marksAnotherLine = lyricsPreviewView.highlight(position: position)
        isPreviewShowingProgress = true
        // A timed refresh within the same line only moves the karaoke
        // progress; every other refresh puts the line back in the middle.
        if isPreviewTracking, marksAnotherLine || !animated {
            scrollPreview(to: position, animated: animated)
        }
        guard playbackState.isPlaying else {
            return
        }
        if lyricsPreviewView.karaokeProgressMoves(at: position) {
            // A covered window shows nothing; uncovering it refreshes again.
            previewMovesEveryFrame = view.window?.occlusionState.contains(.visible) == true
            return
        }
        // Past the last line, check every second, as `LyricsPlaybackCoordinator` does,
        // for a repeat that starts the track over without a state change.
        let delayUntilNextCheck = lyricsPreviewView.nextHighlightChange(after: position)
            .map { max(0, $0 - position) } ?? 1
        let queue = DispatchQueue.main
        previewLineCheck = queue.schedule(
            after: queue.now.advanced(by: .seconds(delayUntilNextCheck)),
            interval: .seconds(42),
            tolerance: .milliseconds(20)
        ) { [weak self] in
            self?.refreshPreviewProgress(animated: true)
        }
    }

    /// At the menu bar's frame rate: what MarqueeLabel's animation reaches
    /// on a 60 Hz display, where following a 120 Hz one doubles the cost for
    /// motion few would tell apart.
    private func setPreviewDisplayLinkRunning(_ isRunning: Bool) {
        guard isRunning != (previewDisplayLink != nil) else {
            return
        }
        guard isRunning else {
            previewDisplayLink = nil
            return
        }
        let framesPerSecond: Float = 60
        let displayLink = DisplayLink(preferredFrameRateRange: DisplayLinkFrameRateRange(
            minimum: framesPerSecond,
            maximum: framesPerSecond,
            preferred: framesPerSecond
        ))
        displayLink.delegatingObject(self)
        previewDisplayLink = displayLink
    }

    private func scrollPreview(to position: TimeInterval, animated: Bool) {
        guard animated else {
            lyricsPreviewView.scroll(position: position)
            return
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.3
            context.allowsImplicitAnimation = true
            context.timingFunction = .swiftOut
            lyricsPreviewView.scroll(position: position)
        }
    }

    // MARK: - ScrollLyricsViewDelegate

    func doubleClickLyricsLine(at position: TimeInterval) {
        guard let lyrics = previewedLyrics,
              panelResults.previewFollowsPlayback(whilePlaying: selectedPlayer.currentTrack?.id) else {
            return
        }
        selectedPlayer.playbackTime = position - lyrics.adjustedTimeDelay
        isPreviewTracking = true
        // Marked at once; the player's next state report confirms it and
        // schedules the line after.
        lyricsPreviewView.highlight(position: position)
        scrollPreview(to: position, animated: true)
    }

    func lyricsViewContextMenu() -> NSMenu {
        // An empty menu is no menu: the preview has nothing to offer there.
        NSMenu()
    }

    func scrollWheelDidStartScroll() {
        isPreviewTracking = false
    }

    func scrollWheelDidEndScroll() {}

    // MARK: - LyricsSourceDelegate

    @MainActor
    func lyricsReceived(lyrics: Lyrics) {
        // Match by session id so plugin-expanded requests still belong.
        guard lyrics.metadata.request?.id == searchRequest?.id else {
            return
        }
        lyrics.filtrate()
        lyrics.recognizeLanguage()
        lyrics.metadata.needsPersist = true
        // Against the app playing now, whatever the panel searched for: a
        // search for another song gives one source's results the same bonus,
        // which reorders that song's copies but lifts no song above another.
        lyrics.markPlayerLyricsSource(playerBundleIdentifier: selectedPlayer.currentPlayerBundleIdentifier)
        // "Use" hands the whole list to the candidate pool, and the
        // next-candidate shortcut may put a result on screen that no
        // comparison and no Score cell has scored yet: scoring it there would
        // write its metadata while the lyrics display queue reads it.
        lyrics.cacheQualityBeforeDisplay()
        panelResults.insert(lyrics, outranks: { lyricsHasHigherPriority($0, over: $1) })
        scheduleArtworkScoring(for: lyrics)
        reloadResultsKeepingSelection()
    }

    /// Reloads the table and puts the selection back on the selected result,
    /// which ranking may have moved to another row.
    private func reloadResultsKeepingSelection() {
        reloadResults()
        if let selectedIndex = panelResults.selectedIndex, selectedIndex != tableView.selectedRow {
            tableView.selectRowIndexes(IndexSet(integer: selectedIndex), byExtendingSelection: false)
        }
        // A bonus that arrived moved the selected result's score.
        updateSelectedResultDetails()
    }

    private func reloadResults() {
        tableView.reloadData()
        updateResultsSummary()
        // A new search empties the list, and the selection with it.
        updateSelectedResultDetails()
    }

    private func updateResultsSummary() {
        controls.resultCountLabel.isHidden = searchResult.isEmpty
        controls.resultCountLabel.stringValue = searchResult.isEmpty ? "" : String.localizedStringWithFormat(
            NSLocalizedString("%lld results", comment: "Search Lyrics panel: how many results the search found"),
            searchResult.count
        )
    }

    /// The selected result's names and tags, beside its cover.
    private func updateSelectedResultDetails() {
        guard let lyrics = panelResults.selectedResult else {
            controls.selectedTitleLabel.stringValue = ""
            controls.selectedArtistLabel.stringValue = ""
            controls.tagsView.setTags([])
            return
        }
        let content = rowContent(for: lyrics)
        controls.selectedTitleLabel.stringValue = content.title
        controls.selectedArtistLabel.stringValue = content.artist
        let featureTags = SearchResultTag.tags(for: LyricsSearchResultFeatures(attachmentTags: lyrics.metadata.attachmentTags))
        switch layout {
        case .split:
            let sourceTag = SearchResultTag(title: content.source, dotColor: content.sourceColor, isEssential: true)
            let scoreTag = SearchResultTag(
                title: String.localizedStringWithFormat(
                    NSLocalizedString("Score %@", comment: "Search Lyrics panel: tag with the selected result's score; the argument is the score, such as 1.24"),
                    content.score.score
                ),
                bonus: content.score.bonus,
                isEssential: true
            )
            controls.tagsView.setTags([sourceTag, scoreTag] + featureTags)
        case .stacked:
            // The table shows the source and the score beside each row.
            controls.tagsView.setTags(featureTags)
        }
    }

    private func scheduleArtworkScoring(for lyrics: Lyrics) {
        guard settings.lyricsSources.artworkSimilarityBoostEnabled,
              let url = lyrics.metadata.artworkURL else { return }
        let artworkScorer = artworkSimilarityScorer
        let task = Task.detached {
            let matched = await artworkScorer.matches(artworkURL: url)
            guard matched, !Task.isCancelled else { return }
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.applyArtworkBonus(to: lyrics)
            }
        }
        artworkScoringTasks.append(task)
    }

    @MainActor
    private func applyArtworkBonus(to lyrics: Lyrics) {
        // The lyrics object may belong to a previous search whose results
        // have already been cleared; identity-check before mutating.
        guard searchResult.contains(where: { $0 === lyrics }) else { return }
        // On the lyrics display queue: a result already applied is the lyrics
        // on screen, and the bonus is kept in its metadata, which that queue
        // reads.
        performOnLyricsDisplayQueue {
            lyrics.artworkMatchBonus = ArtworkSimilarityScorer.matchBonus
        }
        panelResults.rerank(outranks: { lyricsHasHigherPriority($0, over: $1) })
        reloadResultsKeepingSelection()
    }

    // MARK: - TableViewDelegate

    func numberOfRows(in tableView: NSTableView) -> Int {
        return searchResult.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let identifier = tableColumn?.identifier else {
            return nil
        }
        let content = rowContent(for: searchResult[row])
        switch identifier {
        case .searchResultColumnTitle:
            let cellView = tableView.box.makeView(ofClass: SearchResultTextCellView.self)
            cellView.configure(text: content.title, role: .primary)
            return cellView
        case .searchResultColumnArtist:
            let cellView = tableView.box.makeView(ofClass: SearchResultTextCellView.self)
            cellView.configure(text: content.artist, role: .secondary)
            return cellView
        case .searchResultColumnSource:
            let cellView = tableView.box.makeView(ofClass: SearchResultSourceCellView.self)
            cellView.configure(with: content)
            return cellView
        case .searchResultColumnQuality:
            let cellView = tableView.box.makeView(ofClass: SearchResultScoreCellView.self)
            cellView.configure(with: content)
            return cellView
        case .searchResultColumnSummary:
            let cellView = tableView.box.makeView(ofClass: SearchResultSummaryCellView.self)
            cellView.configure(with: content)
            return cellView
        default:
            return nil
        }
    }

    // The score the row was ranked by, plus — when a boost actually moved it —
    // the part of that score the boosts contributed: the artwork-similarity
    // one and the playing app's own source. Without the second half a boosted
    // row just looks inexplicably good.
    private func rowContent(for lyrics: Lyrics) -> SearchResultRowContent {
        let service = lyrics.metadata.service ?? "[lacking]"
        return SearchResultRowContent(
            title: lyrics.idTags[.title] ?? "[lacking]",
            artist: lyrics.idTags[.artist] ?? "[lacking]",
            source: service,
            sourceColor: LyricsProviders.ServiceID(serviceName: service)?.searchResultDotColor,
            score: LyricsSearchResultScoreText(
                score: effectiveQuality(lyrics),
                bonus: effectiveArtworkBonus(lyrics) + effectivePlayerLyricsSourceBonus(lyrics)
            )
        )
    }

    /// From macOS 27 a click selects a row without making the table the first
    /// responder, so the selection stays grey and the arrow keys go to the
    /// search field; a click on a result hands the focus to the table.
    @objc private func resultClicked(_ sender: Any?) {
        guard tableView.clickedRow >= 0, view.window?.firstResponder !== tableView else {
            return
        }
        view.window?.makeFirstResponder(tableView)
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        let index = tableView.selectedRow
        panelResults.select(at: index >= 0 ? index : nil)
        showSelectedResultInPreview()
        updateSelectedResultDetails()
        guard index >= 0 else {
            return
        }
        updateImage()
    }

    /// Dragging a result out: a lyrics file for Finder, the lyrics' text for a
    /// text editor.
    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> (any NSPasteboardWriting)? {
        let lyrics = searchResult[row]
        return LyricsFilePromiseProvider(
            fileName: LyricsStoragePolicy.draggedResultFileName(
                lyricsTitle: lyrics.idTags[.title],
                lyricsArtist: lyrics.idTags[.artist],
                trackTitle: lyrics.metadata.title,
                trackArtist: lyrics.metadata.artist
            ),
            contents: lyrics.description,
            // Exported by the app's Info.plist; a promise of a type that does
            // not conform to public.data raises.
            fileType: "org.lyricsx.lrcx"
        )
    }

    // MARK: - NSSearchFieldDelegate

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            searchAction(nil)
            return true
        }
        return false
    }

    private func updateImage() {
        let index = tableView.selectedRow
        guard index >= 0 else {
            return
        }
        let lyrics = searchResult[index]
        guard let url = lyrics.metadata.artworkURL else {
            NSLog("[SearchArtwork] index=%d, service=%@, artworkURL=nil", index, lyrics.metadata.service ?? "unknown")
            artworkView.image = #imageLiteral(resourceName: "missing_artwork")
            return
        }

        NSLog("[SearchArtwork] index=%d, service=%@, url=%@", index, lyrics.metadata.service ?? "unknown", url.absoluteString)

        if let cacheImage = imageCache.object(forKey: url as NSURL) {
            artworkView.image = cacheImage
            return
        }

        artworkView.image = #imageLiteral(resourceName: "missing_artwork")

        URLSession.shared.dataTask(with: url) { [weak self] data, response, error in
            guard let data = data, error == nil else {
                NSLog("[SearchArtwork] download FAILED: %@", error?.localizedDescription ?? "unknown")
                return
            }

            let httpResponse = response as? HTTPURLResponse
            NSLog("[SearchArtwork] download OK: %d bytes, HTTP %d, contentType=%@", data.count, httpResponse?.statusCode ?? 0, httpResponse?.value(forHTTPHeaderField: "Content-Type") ?? "unknown")

            guard let image = NSImage(data: data) else {
                let preview = String(data: data.prefix(200), encoding: .utf8) ?? "(binary)"
                NSLog("[SearchArtwork] NSImage init FAILED, data preview: %@", preview)
                return
            }

            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.imageCache.setObject(image, forKey: url as NSURL)
                guard self.panelResults.selectedResult?.metadata.artworkURL == url else { return }

                // NSCache can evict the image immediately. Looking it up again
                // via updateImage() would start another request on every miss.
                self.artworkView.image = image
            }
        }.resume()
    }
}

// MARK: - DisplayLinkDelegate

extension SearchLyricsViewController: DisplayLinkDelegate {
    /// On the main thread: MSDisplayLink delivers every frame there.
    func synchronization(context: DisplayLinkCallbackContext) {
        refreshPreviewProgress(animated: true)
    }
}
