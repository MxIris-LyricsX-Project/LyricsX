import LyricsXSettings
import SwiftUI
import UIFoundationSettingsUI

/// The keywords whose lyrics lines the filter hides, one editable row each,
/// with buttons that add a row, remove one and restore the default keywords:
/// in a row under the list in the sidebar style's form, or, in the classic
/// style, as the old pane laid them out — small + and − buttons against the
/// list's bottom edge and Reset at the bottom right.
///
/// Every edit is stored as it is made, so the lyrics on screen follow while
/// the user types; the old pane stored its list only when it closed. Going
/// away and closing the window store at once what the rows hold. Which rows
/// are stored, and when the stored keywords replace the rows, is
/// `FilterKeywordList`'s, tested in `LyricsXSettingsTests`.
struct FilterKeywordListEditor: View {
    /// Where the buttons go; both looks edit the keywords the same way.
    enum Style {
        /// The buttons in a row under the list: + and −, then Reset at the
        /// trailing end.
        case sidebar
        /// The old pane's: + and − as small square buttons against the
        /// list's bottom edge, Reset on a row of its own at the trailing end.
        case classic
    }

    /// The old pane's + and − buttons were 20 pt squares.
    private static let classicEditingButtonSide: CGFloat = 20

    /// The old pane's Reset button: its top 28 pt below the list's bottom
    /// edge (the list ended 72 pt above the pane's bottom, Reset 20 pt above
    /// it and 24 pt tall), so 9 pt below the + and − buttons, which overlap
    /// the list's edge by a point.
    private static let classicResetButtonDistanceBelowList: CGFloat = 28
    private static var classicEditingButtonsToResetButtonSpacing: CGFloat {
        classicResetButtonDistanceBelowList - (classicEditingButtonSide - 1)
    }

    private let style: Style

    @Setting(\.filter)
    private var filter

    @State
    private var keywordList: FilterKeywordList

    @State
    private var selectedRowIdentifier: FilterKeywordList.Row.ID?

    @FocusState
    private var focusedRowIdentifier: FilterKeywordList.Row.ID?

    init(style: Style = .sidebar) {
        self.style = style
        _keywordList = State(initialValue: FilterKeywordList(keywords: Setting(\.filter.lyricsFilterKeys).wrappedValue))
    }

    var body: some View {
        switch style {
        case .sidebar:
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
        case .classic:
            VStack(alignment: .leading, spacing: 0) {
                keywordTable
                classicEditingButtons
                    // Shares its top border with the list's bottom one.
                    .padding(.top, -1)
                HStack {
                    Spacer()
                    Button("Reset", action: resetKeywords)
                }
                .padding(.top, Self.classicEditingButtonsToResetButtonSpacing)
            }
        }
    }

    /// The rows, stored as they are edited, when the list goes away and when
    /// the window closes.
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
        .onChange(of: filter.lyricsFilterKeys) { _, storedKeywords in
            keywordList.follow(storedKeywords: storedKeywords)
        }
        .onChange(of: keywordList) {
            storeEditedKeywords()
        }
        .onDisappear(perform: storeEditedKeywords)
        .onSettingsWindowClose(perform: storeEditedKeywords)
    }

    /// The old pane's + and −: two small squares side by side, a line
    /// between them and one around both.
    private var classicEditingButtons: some View {
        HStack(spacing: 0) {
            Button(action: addKeyword) {
                classicEditingButtonLabel("Add Keyword", systemImage: "plus")
            }
            .help("Add Keyword")
            Divider()
            Button(action: removeKeyword) {
                classicEditingButtonLabel("Remove Keyword", systemImage: "minus")
            }
            .help("Remove Keyword")
            .disabled(removableRowIdentifier == nil)
        }
        .frame(height: Self.classicEditingButtonSide)
        .buttonStyle(.borderless)
        .labelStyle(.iconOnly)
        .imageScale(.small)
        .fixedSize(horizontal: true, vertical: false)
        .overlay {
            Rectangle()
                .strokeBorder(Color(nsColor: .separatorColor))
        }
    }

    /// A classic + or − button's icon, clickable across its whole square.
    private func classicEditingButtonLabel(_ title: LocalizedStringKey, systemImage: String) -> some View {
        Label(title, systemImage: systemImage)
            .frame(width: Self.classicEditingButtonSide, height: Self.classicEditingButtonSide)
            .contentShape(Rectangle())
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
