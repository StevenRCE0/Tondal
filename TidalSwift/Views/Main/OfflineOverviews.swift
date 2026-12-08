//
//  OfflineOverviews.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 07.01.20.
//  Copyright © 2020 Melvin Gundlach. All rights reserved.
//

import SwiftUI
import TidalSwiftLib

private let offlinePlaylistSortOptions: [CollectionSortOption<PlaylistSorting>] = [
	.init(title: "Title", value: .title),
	.init(title: "Last Updated", value: .lastUpdated),
	.init(title: "Created", value: .created),
	.init(title: "Type", value: .type)
]

private let offlineAlbumSortOptions: [CollectionSortOption<AlbumSorting>] = [
	.init(title: "Title", value: .title),
	.init(title: "Artist", value: .artists),
	.init(title: "Release Date", value: .releaseDate),
	.init(title: "Duration", value: .duration),
	.init(title: "Popularity", value: .popularity)
]

private let offlineTrackSortOptions: [CollectionSortOption<TrackSorting>] = [
	.init(title: "Title", value: .title),
	.init(title: "Artist", value: .artists),
	.init(title: "Album", value: .album),
	.init(title: "Release Date", value: .albumReleaseDate),
	.init(title: "Popularity", value: .popularity)
]

private let offlineVideoSortOptions: [CollectionSortOption<VideoSorting>] = [
	.init(title: "Title", value: .title),
	.init(title: "Artist", value: .artists),
	.init(title: "Release Date", value: .releaseDate),
	.init(title: "Duration", value: .duration),
	.init(title: "Popularity", value: .popularity)
]

struct OfflinePlaylistsView: View {
	let session: Session
	let player: Player
	
	@Environment(ViewState.self) private var viewState
	@Environment(SortingState.self) private var sortingState
	@Environment(\.columnIndex) private var columnIndex
	
	@State private var filter = PlaylistFilter()
	
	private var allPlaylists: [Playlist] {
		viewState.view(at: columnIndex)?.playlists ?? []
	}
	
	private var filteredPlaylists: [Playlist] {
		allPlaylists
			.filter { filter.matches($0, isOffline: { _ in true }) }
			.sortedPlaylists(by: sortingState.offlinePlaylistSorting)
			.reversed(sortingState.offlinePlaylistReversed)
	}
	
	private var summaryDescription: String {
		let sortTitle = offlinePlaylistSortOptions.first { $0.value == sortingState.offlinePlaylistSorting }?.title
		return CollectionSummaryBuilder.description(
			sortTitle: sortTitle,
			sortReversed: sortingState.offlinePlaylistReversed,
			filterParts: filter.summaryParts
		)
	}
	
	var body: some View {
		@Bindable var sortingState = sortingState
		let playlists = filteredPlaylists
		
		VStack(spacing: 0) {
			CollectionControlBar(
				title: "Offline Playlists",
				summaryDescription: summaryDescription,
				subtitle: viewState.view(at: columnIndex)?.playlists != nil ? CollectionSummaryBuilder.countSubtitle(filteredCount: playlists.count, totalCount: allPlaylists.count, singular: "Playlist", plural: "Playlists") : nil,
				filterText: $filter.searchText,
				searchPlaceholder: "Filter playlists…",
				hasActiveFilters: filter.hasActiveFilters,
				onResetFilters: { filter.reset() }
			) {
				PlaylistFilterColumns(
					filter: $filter,
					sortSelection: $sortingState.offlinePlaylistSorting,
					sortOptions: offlinePlaylistSortOptions,
					sortReversed: $sortingState.offlinePlaylistReversed,
					showOfflineToggle: false
				)
			}
			
			ScrollView {
				VStack(alignment: .leading) {
					if viewState.view(at: columnIndex)?.playlists != nil {
						PlaylistGrid(playlists: playlists, session: session, player: player)
					}
					Spacer(minLength: 0)
				}
				.columnContentPadding()
			}
		}
	}
}

struct OfflineAlbumsView: View {
	let session: Session
	let player: Player
	
	@Environment(ViewState.self) private var viewState
	@Environment(SortingState.self) private var sortingState
	@Environment(\.columnIndex) private var columnIndex
	
	@State private var filter = AlbumFilter()
	
	private var allAlbums: [Album] {
		viewState.view(at: columnIndex)?.albums ?? []
	}
	
	private var filteredAlbums: [Album] {
		allAlbums
			.filter { filter.matches($0, isOffline: { _ in true }) }
			.sortedAlbums(by: sortingState.offlineAlbumSorting)
			.reversed(sortingState.offlineAlbumReversed)
	}
	
	private var summaryDescription: String {
		let sortTitle = offlineAlbumSortOptions.first { $0.value == sortingState.offlineAlbumSorting }?.title
		return CollectionSummaryBuilder.description(
			sortTitle: sortTitle,
			sortReversed: sortingState.offlineAlbumReversed,
			filterParts: filter.summaryParts
		)
	}
	
	var body: some View {
		@Bindable var sortingState = sortingState
		let albums = filteredAlbums
		
		VStack(spacing: 0) {
			CollectionControlBar(
				title: "Offline Albums",
				summaryDescription: summaryDescription,
				subtitle: viewState.view(at: columnIndex)?.albums != nil ? CollectionSummaryBuilder.countSubtitle(filteredCount: albums.count, totalCount: allAlbums.count, singular: "Album", plural: "Albums") : nil,
				filterText: $filter.searchText,
				searchPlaceholder: "Filter albums or artists…",
				hasActiveFilters: filter.hasActiveFilters,
				onResetFilters: { filter.reset() }
			) {
				AlbumFilterColumns(
					filter: $filter,
					sortSelection: $sortingState.offlineAlbumSorting,
					sortOptions: offlineAlbumSortOptions,
					sortReversed: $sortingState.offlineAlbumReversed,
					showOfflineToggle: false
				)
			}
			
			ScrollView {
				VStack(alignment: .leading) {
					if viewState.view(at: columnIndex)?.albums != nil {
						AlbumGrid(albums: albums, showArtists: true, session: session, player: player)
					}
					Spacer(minLength: 0)
				}
				.columnContentPadding()
			}
		}
	}
}

struct OfflineTracksView: View {
	let session: Session
	let player: Player
	
	@Environment(ViewState.self) private var viewState
	@Environment(SortingState.self) private var sortingState
	@Environment(\.columnIndex) private var columnIndex
	
	@State private var filter = TrackFilter()
	@State private var displayedTracks: [Track] = []
	
	private var allTracks: [Track] {
		viewState.view(at: columnIndex)?.tracks ?? []
	}
	
	private func updateDisplayedTracks() {
		let base: [Track]
		if filter.hasActiveFilters {
			base = allTracks.filter { filter.matches($0, isOffline: { _ in true }) }
		} else {
			base = allTracks
		}
		displayedTracks = base
			.sortedTracks(by: sortingState.offlineTrackSorting)
			.reversed(sortingState.offlineTrackReversed)
	}
	
	private var summaryDescription: String {
		let sortTitle = offlineTrackSortOptions.first { $0.value == sortingState.offlineTrackSorting }?.title
		return CollectionSummaryBuilder.description(
			sortTitle: sortTitle,
			sortReversed: sortingState.offlineTrackReversed,
			filterParts: filter.summaryParts
		)
	}
	
	var body: some View {
		@Bindable var sortingState = sortingState
		
		VStack(spacing: 0) {
			CollectionControlBar(
				title: "Offline Tracks",
				summaryDescription: summaryDescription,
				subtitle: viewState.view(at: columnIndex)?.tracks != nil ? CollectionSummaryBuilder.countSubtitle(filteredCount: displayedTracks.count, totalCount: allTracks.count, singular: "Track", plural: "Tracks") : nil,
				filterText: $filter.searchText,
				searchPlaceholder: "Filter tracks, artists, or albums…",
				hasActiveFilters: filter.hasActiveFilters,
				onResetFilters: { filter.reset() }
			) {
				TrackFilterColumns(
					filter: $filter,
					sortSelection: $sortingState.offlineTrackSorting,
					sortOptions: offlineTrackSortOptions,
					sortReversed: $sortingState.offlineTrackReversed,
					showOfflineToggle: false
				)
			}
			.onAppear {
				updateDisplayedTracks()
			}
			.onChange(of: CollectionChangeKey(count: allTracks.count, firstId: allTracks.first?.id, lastId: allTracks.last?.id, loadingState: viewState.view(at: columnIndex)?.loadingState)) { _, _ in
				updateDisplayedTracks()
			}
			.onChange(of: filter) { _, _ in
				updateDisplayedTracks()
			}
			.onChange(of: sortingState.offlineTrackSorting) { _, _ in
				updateDisplayedTracks()
			}
			.onChange(of: sortingState.offlineTrackReversed) { _, _ in
				updateDisplayedTracks()
			}
			
			ScrollView {
				VStack(alignment: .leading) {
					if viewState.view(at: columnIndex)?.tracks != nil {
						TrackList(tracks: displayedTracks, showCover: true, showAlbumTrackNumber: false, showArtist: true, showAlbum: true, playlist: nil, session: session, player: player)
					}
					Spacer(minLength: 0)
				}
				.columnContentPadding()
			}
		}
	}
}

struct OfflineVideosView: View {
	let session: Session
	let player: Player
	
	@Environment(ViewState.self) private var viewState
	@Environment(SortingState.self) private var sortingState
	@Environment(\.columnIndex) private var columnIndex
	
	@State private var filter = VideoFilter()
	
	private var allVideos: [Video] {
		viewState.view(at: columnIndex)?.videos ?? []
	}
	
	private var filteredVideos: [Video] {
		allVideos
			.filter { filter.matches($0, isOffline: { _ in true }) }
			.sortedVideos(by: sortingState.offlineVideoSorting)
			.reversed(sortingState.offlineVideoReversed)
	}
	
	private var summaryDescription: String {
		let sortTitle = offlineVideoSortOptions.first { $0.value == sortingState.offlineVideoSorting }?.title
		return CollectionSummaryBuilder.description(
			sortTitle: sortTitle,
			sortReversed: sortingState.offlineVideoReversed,
			filterParts: filter.summaryParts
		)
	}
	
	var body: some View {
		@Bindable var sortingState = sortingState
		let videos = filteredVideos
		
		VStack(spacing: 0) {
			CollectionControlBar(
				title: "Offline Videos",
				summaryDescription: summaryDescription,
				subtitle: viewState.view(at: columnIndex)?.videos != nil ? CollectionSummaryBuilder.countSubtitle(filteredCount: videos.count, totalCount: allVideos.count, singular: "Video", plural: "Videos") : nil,
				filterText: $filter.searchText,
				searchPlaceholder: "Filter videos or artists…",
				hasActiveFilters: filter.hasActiveFilters,
				onResetFilters: { filter.reset() }
			) {
				VideoFilterColumns(
					filter: $filter,
					sortSelection: $sortingState.offlineVideoSorting,
					sortOptions: offlineVideoSortOptions,
					sortReversed: $sortingState.offlineVideoReversed,
					showOfflineToggle: false
				)
			}
			
			ScrollView {
				VStack(alignment: .leading) {
					if viewState.view(at: columnIndex)?.videos != nil {
						VideoGrid(videos: videos, showArtists: true, session: session, player: player)
					}
					Spacer(minLength: 0)
				}
				.columnContentPadding()
			}
		}
	}
}
