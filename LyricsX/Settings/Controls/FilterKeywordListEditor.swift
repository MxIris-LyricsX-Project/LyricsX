import LyricsXSettings
import SwiftUI
import UIFoundationSettingsUI

/// The keywords whose lyrics lines the filter hides, one editable row each,
/// with buttons that add a row, remove one and restore the default keywords.
///
/// Every edit is stored as it is made, so the lyrics on screen follow while
/// the user types; the old pane stored its list only when it closed. Going
/// away and closing the window store at once what the rows hold. Which rows
/// are stored, and when the stored keywords replace the rows, is
/// `FilterKeywordList`'s, tested in `LyricsXSettingsTests`.
struct FilterKeywordListEditor: View {
    @Setting(\.filter)
    private var filter

    @State
    private var keywordList: FilterKeywordList

    @State
    private var selectedRowIdentifier: FilterKeywordList.Row.ID?

    @FocusState
    private var focusedRowIdentifier: FilterKeywordList.Row.ID?

    init() {
        _keywordList = State(initialValue: FilterKeywordList(keywords: Setting(\.filter.lyricsFilterKeys).wrappedValue))
    }

    var body: some View {
        List(selection: $selectedRowIdentifier) {
            ForEach($keywordList.rows) { $row in
                TextField("Keyword", text: $row.keyword, prompt: Text("Keyword"))
                    .textFieldStyle(.plain)
                    .labelsHidden()
                    .focused($focusedRowIdentifier, equals: row.id)
            }
        }
        .listStyle(.bordered)
        .alternatingRowBackgrounds()
        .frame(height: 260)
        .onDeleteCommand(perform: removeKeyword)
        .onChange(of: filter.lyricsFilterKeys) { _, storedKeywords in
            keywordList.follow(storedKeywords: storedKeywords)
        }
        .onChange(of: keywordList) {
            storeEditedKeywords()
        }
        .onDisappear(perform: storeEditedKeywords)
        .onSettingsWindowClose(perform: storeEditedKeywords)
        HStack {
            Button("Add Keyword", systemImage: "plus", action: addKeyword)
                .help("Add Keyword")
            Button("Remove Keyword", systemImage: "minus", action: removeKeyword)
                .help("Remove Keyword")
                .disabled(removableRowIdentifier == nil)
            Spacer()
            Button("Reset", action: resetKeywords)
        }
        .labelStyle(.iconOnly)
    }

    /// Stores the rows' keywords, unless they are stored already.
    ///
    /// Each edit is stored by `onChange(of: keywordList)`, on the next
    /// update. Closing the window ends editing — handing a row the
    /// composition an input method was still holding — just before the window
    /// goes off screen, where it may not get that update; so closing it, and
    /// going away, store here at once.
    private func storeEditedKeywords() {
        if let keywords = keywordList.keywordsToStore(over: filter.lyricsFilterKeys) {
            filter.lyricsFilterKeys = keywords
        }
    }

    /// The row − removes: the selected one, or else the one being typed into
    /// (clicking into a row's text field does not select the row).
    private var removableRowIdentifier: FilterKeywordList.Row.ID? {
        selectedRowIdentifier ?? focusedRowIdentifier
    }

    private func addKeyword() {
        let addedRowIdentifier = keywordList.appendBlankRow()
        selectedRowIdentifier = addedRowIdentifier
        // The row's text field exists only once the list has drawn it.
        Task { @MainActor in
            focusedRowIdentifier = addedRowIdentifier
        }
    }

    private func removeKeyword() {
        guard let removableRowIdentifier else { return }
        keywordList.removeRows(withIdentifiers: [removableRowIdentifier])
        selectedRowIdentifier = nil
    }

    private func resetKeywords() {
        keywordList.restoreDefaultKeywords(in: &filter)
        selectedRowIdentifier = nil
    }
}
