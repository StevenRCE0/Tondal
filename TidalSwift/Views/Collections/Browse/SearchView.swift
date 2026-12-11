//
//  SearchView.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 05.09.19.
//  Copyright © 2019 Melvin Gundlach. All rights reserved.
//

import OSLog
import SwiftUI
import TidalSwiftLib

private let logger = Logger(category: "SearchView")

struct SearchView: View {
    let session: Session
    let player: Player

    @Environment(ViewState.self) private var viewState
    @Environment(\.columnID) private var columnID

    init(session: Session, player: Player) {
        logger.debug("init SearchView")
        self.session = session
        self.player = player
    }

    var body: some View {
        VStack(spacing: 0) {
            SearchHeaderBar()

            ScrollView(.vertical) {
                VStack(alignment: .leading) {
                    if let results = viewState.view(id: columnID)?.searchResponse {
                        if !results.artists.isEmpty {
                            SearchResultRow(title: "Artists", items: .artists(results.artists)) {
                                ForEach(results.artists) { ArtistGridItem(artist: $0, session: session, player: player) }
                            }
                            Divider()
                        }
                        if !results.albums.isEmpty {
                            SearchResultRow(title: "Albums", items: .albums(results.albums)) {
                                ForEach(results.albums) { AlbumGridItem(album: $0, showArtists: true, session: session, player: player) }
                            }
                            Divider()
                        }
                        if !results.playlists.isEmpty {
                            SearchResultRow(title: "Playlists", items: .playlists(results.playlists)) {
                                ForEach(results.playlists) { PlaylistGridItem(playlist: $0, session: session, player: player) }
                            }
                            Divider()
                        }
                        if !results.tracks.isEmpty {
                            SearchResultRow(title: "Tracks") {
                                ForEach(results.tracks) { TrackGridItem(track: $0, showArtist: true, session: session, player: player) }
                            }
                            Divider()
                        }
                        if !results.videos.isEmpty {
                            SearchResultRow(title: "Videos") {
                                ForEach(results.videos) { VideoGridItem(video: $0, showArtist: true, session: session, player: player) }
                            }
                        }
                        if results.artists.isEmpty && results.albums.isEmpty && results.playlists.isEmpty
                            && results.tracks.isEmpty && results.videos.isEmpty
                        {
                            Text("No Results")
                                .font(.callout)
                                .padding(.horizontal, Column.contentInset)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .columnContentPadding(horizontal: false)
            }
        }
    }
}

struct SearchHeaderBar: View {
    @Environment(ViewState.self) private var viewState

    var body: some View {
        ColumnHeaderBar(
            titleContent: {
                CollectionTitleText(
                    title: CollectionSummaryBuilder.title(
                        "Search",
                        searchingFor: viewState.searchTerm.trimmingCharacters(in: .whitespacesAndNewlines)
                    ),
                    summaryDescription: CollectionSummaryBuilder.searchScope("service catalogue")
                )
            },
            subtitleContent: { EmptyView() },
            trailingContent: { EmptyView() }
        )
    }
}

private struct SearchResultRow<Content: View>: View {
    let title: String
    var items: CollectionItems? = nil
    @ViewBuilder let content: () -> Content

    @Environment(ViewState.self) private var viewState
    @Environment(\.columnID) private var columnID
    @State private var selection = CollectionSelection()

    var body: some View {
        VStack(alignment: .leading) {
            Text(title)
                .font(.serifHeading(size: 22, weight: .semibold))
                .padding(.horizontal)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top) {
                    content()
                }
                .padding(Tile.rowInset)
                .collectionNavigation(items?.navigation(in: viewState, from: columnID), selection: selection, layout: .row)
            }
        }
    }
}
