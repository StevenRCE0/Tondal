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
    @Environment(\.columnIndex) private var columnIndex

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
                    if let searchResponse = viewState.view(at: columnIndex)?
                        .searchResponse
                    {
                        if !searchResponse.artists.isEmpty {
                            SearchViewArtists(
                                artists: searchResponse.artists,
                                session: session,
                                player: player
                            )
                            Divider()
                        }
                        if !searchResponse.albums.isEmpty {
                            SearchViewAlbums(
                                albums: searchResponse.albums,
                                session: session,
                                player: player
                            )
                            Divider()
                        }
                        if !searchResponse.playlists.isEmpty {
                            SearchViewPlaylists(
                                playlists: searchResponse.playlists,
                                session: session,
                                player: player
                            )
                            Divider()
                        }
                        if !searchResponse.tracks.isEmpty {
                            SearchViewTracks(
                                tracks: searchResponse.tracks,
                                session: session,
                                player: player
                            )
                            Divider()
                        }
                        if !searchResponse.videos.isEmpty {
                            SearchViewVideos(
                                videos: searchResponse.videos,
                                session: session,
                                player: player
                            )
                        }
                        if searchResponse.artists.isEmpty
                            && searchResponse.albums.isEmpty
                            && searchResponse.playlists.isEmpty
                            && searchResponse.tracks.isEmpty
                            && searchResponse.videos.isEmpty
                        {
                            Text("No Results")
                                .font(.callout)
                                .padding(.horizontal, ColumnLayout.contentInset)
                        }
                    }
                    Spacer(minLength: 0)
                }
                // The sections pad their own sides
                .columnContentPadding(horizontal: false)
            }
        }
    }
}

/// The header of the search results, also shown while they load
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

private struct SearchViewArtists: View {
    let artists: [Artist]
    let session: Session
    let player: Player

    var body: some View {
        VStack(alignment: .leading) {
            Text("Artists")
                .font(.serifHeading(size: 22, weight: .semibold))
                .padding(.horizontal)

            ScrollView(.horizontal) {
                LazyHStack(alignment: .top) {
                    ForEach(artists) { artist in
                        ArtistGridItem(
                            artist: artist,
                            session: session,
                            player: player
                        )
                    }
                }
                .padding(10)
            }
        }
    }
}

private struct SearchViewAlbums: View {
    let albums: [Album]
    let session: Session
    let player: Player

    var body: some View {
        VStack(alignment: .leading) {
            Text("Albums")
                .font(.serifHeading(size: 22, weight: .semibold))
                .padding(.horizontal)

            ScrollView(.horizontal) {
                LazyHStack(alignment: .top) {
                    ForEach(albums) { album in
                        AlbumGridItem(
                            album: album,
                            showArtists: true,
                            session: session,
                            player: player
                        )
                    }
                }
                .padding(10)
            }
        }
    }
}

private struct SearchViewPlaylists: View {
    let playlists: [Playlist]
    let session: Session
    let player: Player

    var body: some View {
        VStack(alignment: .leading) {
            Text("Playlists")
                .font(.serifHeading(size: 22, weight: .semibold))
                .padding(.horizontal)

            ScrollView(.horizontal) {
                LazyHStack(alignment: .top) {
                    ForEach(playlists) { playlist in
                        PlaylistGridItem(
                            playlist: playlist,
                            session: session,
                            player: player
                        )
                    }
                }
                .padding(10)
            }
        }
    }
}

private struct SearchViewTracks: View {
    let tracks: [Track]
    let session: Session
    let player: Player

    var body: some View {
        VStack(alignment: .leading) {
            Text("Tracks")
                .font(.serifHeading(size: 22, weight: .semibold))
                .padding(.horizontal)

            ScrollView(.horizontal) {
                LazyHStack(alignment: .top) {
                    ForEach(tracks) { track in
                        TrackGridItem(
                            track: track,
                            showArtist: true,
                            session: session,
                            player: player
                        )
                    }
                }
                .padding(10)
            }
        }
    }
}

private struct SearchViewVideos: View {
    let videos: [Video]
    let session: Session
    let player: Player

    var body: some View {
        VStack(alignment: .leading) {
            Text("Videos")
                .font(.serifHeading(size: 22, weight: .semibold))
                .padding(.horizontal)

            ScrollView(.horizontal) {
                LazyHStack(alignment: .top) {
                    ForEach(videos) { video in
                        VideoGridItem(
                            video: video,
                            showArtist: true,
                            session: session,
                            player: player
                        )
                    }
                }
                .padding(10)
            }
        }
    }
}
