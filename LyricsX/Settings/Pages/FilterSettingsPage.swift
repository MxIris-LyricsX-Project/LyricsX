import LyricsXSettings
import SwiftUI
import UIFoundationSettingsUI

/// The Filter page: the lyrics filter's switch, and the keywords whose lines
/// it hides.
///
/// Every edit is stored as it is made, so the lyrics on screen follow while
/// the user types; the old pane stored its list only when it closed. Which
/// rows are stored, and when the stored keywords replace the rows, is
/// `FilterKeywordList`'s, tested in `LyricsXSettingsTests`.
struct FilterSettingsPage: View {
    static var settingsPage: SettingsPage {
        SettingsPage(
            String(localized: "Filter", comment: "Title of the settings page for the lyrics filter."),
            id: SettingsPageIdentifier.filter.rawValue,
            symbol: "line.3.horizontal.decrease"
        ) {
            FilterSettingsPage()
        }
    }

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
        SettingsForm {
            Section {
                Toggle(isOn: $filter.lyricsFilterEnabled) {
                    Text("Enable lyrics filter")
                    Text("Lyrics lines matching following rules will be ignored. Use \"/\" to start a regular expression.")
                }
            }

            Section {
                keywordTable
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
        }
        .onChange(of: filter.lyricsFilterKeys) { _, storedKeywords in
            keywordList.follow(storedKeywords: storedKeywords)
        }
        .onChange(of: keywordList) { _, editedKeywordList in
            if let keywords = editedKeywordList.keywordsToStore(over: filter.lyricsFilterKeys) {
                filter.lyricsFilterKeys = keywords
            }
        }
    }

    private var keywordTable: some View {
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
