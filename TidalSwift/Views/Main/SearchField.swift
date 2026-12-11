//
//  SearchField.swift
//  TidalSwift
//

import OSLog
import SwiftUI
import TidalSwiftLib

private let logger = Logger(category: "SearchField")

enum SearchOption: Int, CaseIterable, Identifiable {
    case catalogue
    case playlists
    case albums
    case tracks
    case videos
    case artists

    static let collections: [SearchOption] = [
        .albums, .artists, .playlists, .tracks, .videos,
    ]

    var id: Int { rawValue }

    var isCollection: Bool { self != .catalogue }

    var title: String {
        switch self {
        case .catalogue: "Service Catalogue"
        case .playlists: "Playlists"
        case .albums: "Albums"
        case .tracks: "Tracks"
        case .videos: "Videos"
        case .artists: "Artists"
        }
    }

    var systemImage: String {
        switch self {
        case .catalogue: "magnifyingglass"
        case .playlists: "music.note.list"
        case .albums: "opticaldisc"
        case .tracks: "music.note"
        case .videos: "film"
        case .artists: "mic"
        }
    }

    var targetViewType: ViewType {
        switch self {
        case .catalogue: .search
        case .playlists: .libraryPlaylists
        case .albums: .libraryAlbums
        case .tracks: .libraryTracks
        case .videos: .libraryVideos
        case .artists: .libraryArtists
        }
    }
}

struct SearchField: View {
    @Binding var selection: ViewType?

    @Environment(ViewState.self) private var viewState

    @State private var searchTerm: String
    @State private var isFocused = false
    @State private var activeOption: SearchOption?

    let iconCenterX: CGFloat?

    init(selection: Binding<ViewType?>, searchTerm: String, iconCenterX: CGFloat?) {
        self._selection = selection
        self.iconCenterX = iconCenterX
        self._searchTerm = State(initialValue: searchTerm)
        self._activeOption = State(
            initialValue: searchTerm.isEmpty ? nil : .catalogue
        )
    }

    private var trimmedQuery: String {
        searchTerm.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var liveCollection: SearchOption? {
        guard let activeOption, activeOption.isCollection else {
            return nil
        }
        return activeOption
    }

    var body: some View {
        field
            .focusedSceneValue(\.searchFieldFocus, $isFocused)
            .onChange(of: selection) { _, newValue in
                if newValue != activeOption?.targetViewType {
                    isFocused = false
                    endSearch()
                } else if activeOption == .catalogue {
                    viewState.collectionFilterText = ""
                } else {
                    viewState.searchTerm = ""
                    viewState.lastSearchTerm = ""
                }
            }
    }

    @ViewBuilder private var field: some View {
        #if canImport(AppKit)
            NativeSearchField(
                prompt: "Search",
                text: $searchTerm,
                isFocused: $isFocused,
                suggestions: suggestionSections,
                onSelect: { commitSearch(option: $0) },
                onSubmit: { commitSearch(option: liveCollection ?? .catalogue) },
                onClear: clearField,
                iconCenterX: iconCenterX
            )
        #else
            TextField("Search", text: $searchTerm)
                .textFieldStyle(.roundedBorder)
                .controlSize(.large)
                .onSubmit {
                    commitSearch(option: liveCollection ?? .catalogue)
                }
        #endif
    }

    #if canImport(AppKit)
        private func suggestionSections(for text: String) -> [NSSuggestionItemSection<SearchOption>] {
            let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !query.isEmpty, TidalLink(string: query) == nil else {
                return []
            }
            func item(_ option: SearchOption) -> NSSuggestionItem<SearchOption> {
                var item = NSSuggestionItem(representedValue: option, title: option.title)
                item.image = NSImage(systemSymbolName: option.systemImage, accessibilityDescription: nil)
                return item
            }
            return [
                NSSuggestionItemSection(items: [item(.catalogue)]),
                NSSuggestionItemSection(title: "Collections", items: SearchOption.collections.map(item)),
            ]
        }
    #endif

    private func commitSearch(option: SearchOption) {
        let query = trimmedQuery
        logger.debug("Search Commit (\(option.title)): \(query)")
        isFocused = false
        guard !query.isEmpty else {
            return
        }
        if let link = TidalLink(string: query) {
            Task {
                endSearch()
            }
            viewState.open(link)
            return
        }
        activeOption = option
        if option.isCollection {
            viewState.collectionFilterText = query
            if selection != option.targetViewType {
                selection = option.targetViewType
            }
        } else {
            viewState.searchTerm = query
            if selection == .search {
                viewState.clearStack()
                viewState.push(view: TidalSwiftView(viewType: .search))
            } else {
                selection = .search
            }
        }
        viewState.scrollRequest = ColumnScrollRequest(columnID: nil)
    }

    private func clearField() {
        searchTerm = ""
        if liveCollection != nil {
            viewState.collectionFilterText = ""
        }
    }

    private func endSearch() {
        searchTerm = ""
        viewState.searchTerm = ""
        viewState.lastSearchTerm = ""
        viewState.collectionFilterText = ""
        activeOption = nil
    }
}

extension FocusedValues {
    @Entry var searchFieldFocus: Binding<Bool>?
}
