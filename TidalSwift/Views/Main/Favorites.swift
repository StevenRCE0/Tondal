//
//  Favorites.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 21.08.19.
//  Copyright © 2019 Melvin Gundlach. All rights reserved.
//

import SwiftUI
import TidalSwiftLib
import OSLog

private let logger = Logger(category: "Favorites")

private let playlistSortOptions: [CollectionSortOption<PlaylistSorting>] = [
	.init(title: "Date Added", value: .dateAdded),
	.init(title: "Title", value: .title),
	.init(title: "Last Updated", value: .lastUpdated),
	.init(title: "Created", value: .created),
	.init(title: "Type", value: .type)
]

private let albumSortOptions: [CollectionSortOption<AlbumSorting>] = [
	.init(title: "Date Added", value: .dateAdded),
	.init(title: "Title", value: .title),
	.init(title: "Artist", value: .artists),
	.init(title: "Release Date", value: .releaseDate),
	.init(title: "Duration", value: .duration),
	.init(title: "Popularity", value: .popularity)
]

private let trackSortOptions: [CollectionSortOption<TrackSorting>] = [
	.init(title: "Date Added", value: .dateAdded),
	.init(title: "Title", value: .title),
	.init(title: "Artist", value: .artists),
	.init(title: "Album", value: .album),
	.init(title: "Release Date", value: .albumReleaseDate),
	.init(title: "Popularity", value: .popularity)
]

private let videoSortOptions: [CollectionSortOption<VideoSorting>] = [
	.init(title: "Date Added", value: .dateAdded),
	.init(title: "Title", value: .title),
	.init(title: "Artist", value: .artists),
	.init(title: "Release Date", value: .releaseDate),
	.init(title: "Duration", value: .duration),
	.init(title: "Popularity", value: .popularity)
]

private let artistSortOptions: [CollectionSortOption<ArtistSorting>] = [
	.init(title: "Date Added", value: .dateAdded),
	.init(title: "Name", value: .name),
	.init(title: "Popularity", value: .popularity)
]

/// The favorite playlists at the root or in a folder
struct FavoritePlaylists: View {
	let session: Session
	let player: Player
	
	@Environment(ViewState.self) private var viewState
	@Environment(SortingState.self) private var sortingState
	@Environment(PlaylistEditingValues.self) private var playlistEditingValues
	@Environment(\.columnIndex) private var columnIndex
	@Environment(Offline.self) private var offline
	
	@State private var filter = PlaylistFilter()
	
	/// Nil at the root
	private var folder: PlaylistFolder? {
		viewState.view(at: columnIndex)?.viewType == .playlistFolder ? viewState.view(at: columnIndex)?.folder : nil
	}
	
	/// Nil if the folders couldn't be loaded
	private var folderItems: [PlaylistFolderItem]? {
		viewState.view(at: columnIndex)?.folderItems
	}
	
	/// In a folder always, at the root if chosen
	private var showsFolders: Bool {
		folderItems != nil && (folder != nil || sortingState.favoritePlaylistShowsFolders)
	}
	
	private var currentSubtitle: String? {
		if let folderItems, showsFolders {
			let folders = filteredFolders(folderItems.folders(in: folder?.id))
			let playlists = filteredPlaylists(folderItems.playlists(in: folder?.id))
			return countText(folders: folders.count, playlists: playlists.count)
		} else if let playlists = viewState.view(at: columnIndex)?.playlists {
			return countText(folders: 0, playlists: filteredPlaylists(playlists).count)
		}
		return nil
	}
	
	private var summaryDescription: String {
		let sortTitle = playlistSortOptions.first { $0.value == sortingState.favoritePlaylistSorting }?.title
		return CollectionSummaryBuilder.description(
			sortTitle: sortTitle,
			sortReversed: sortingState.favoritePlaylistReversed,
			filterParts: filter.summaryParts
		)
	}
	
	var body: some View {
		@Bindable var sortingState = sortingState
		
		VStack(spacing: 0) {
			CollectionControlBar(
				subtitle: currentSubtitle,
				filterText: $filter.searchText,
				searchPlaceholder: "Filter playlists…",
				hasActiveFilters: filter.hasActiveFilters,
				onResetFilters: { filter.reset() }
			) {
				title
			} trailingContent: {
				ViewThatFits(in: .horizontal) {
					HStack(spacing: 8) {
						if folder == nil && folderItems != nil {
							folderModePicker
						}
						if folderItems != nil {
							newFolderButton
						}
						newPlaylistButton
					}
					.fixedSize(horizontal: true, vertical: false)
					
					HeaderMoreMenu {
						if folder == nil && folderItems != nil {
							Picker("View", selection: $sortingState.favoritePlaylistShowsFolders) {
								Text("Folders").tag(true)
								Text("All").tag(false)
							}
							.pickerStyle(.inline)
							Divider()
						}
						if folderItems != nil {
							newFolderButton
						}
						newPlaylistButton
					}
				}
			} filterColumns: {
				PlaylistFilterColumns(
					filter: $filter,
					sortSelection: $sortingState.favoritePlaylistSorting,
					sortOptions: playlistSortOptions,
					sortReversed: $sortingState.favoritePlaylistReversed
				)
			}
			
			ScrollView {
				VStack(alignment: .leading) {
					if let folderItems, showsFolders {
						let folders = filteredFolders(folderItems.folders(in: folder?.id))
						let playlists = filteredPlaylists(folderItems.playlists(in: folder?.id))
						PlaylistGrid(folders: folders, playlists: sorted(playlists), session: session, player: player)
					} else if let playlists = viewState.view(at: columnIndex)?.playlists {
						PlaylistGrid(playlists: sorted(filteredPlaylists(playlists)), session: session, player: player)
					}
					Spacer(minLength: 0)
				}
				.columnContentPadding()
			}
		}
	}
	
	private var folderModePicker: some View {
		@Bindable var sortingState = sortingState
		return Picker(selection: $sortingState.favoritePlaylistShowsFolders, label: EmptyView()) {
			Text("Folders").tag(true)
			Text("All").tag(false)
		}
		.labelsHidden()
		.pickerStyle(.segmented)
		.controlSize(.small)
		.fixedSize()
	}
	
	private var newFolderButton: some View {
		Button {
			playlistEditingValues.folderSheet = .newFolder(parentId: showsFolders ? folder?.id : nil, moving: nil)
		} label: {
			Text("New Folder…")
				.font(.system(size: 12))
				.foregroundStyle(.secondary)
				.lineLimit(1)
				.fixedSize(horizontal: true, vertical: false)
		}
		.buttonStyle(.plain)
	}
	
	private var newPlaylistButton: some View {
		Button {
			playlistEditingValues.folderSheet = .newPlaylist(folderId: showsFolders ? folder?.id : nil)
		} label: {
			Text("New Playlist…")
				.font(.system(size: 12))
				.foregroundStyle(.secondary)
				.lineLimit(1)
				.fixedSize(horizontal: true, vertical: false)
		}
		.buttonStyle(.plain)
	}
	
	/// The folder's path, whose levels go back to them
	@ViewBuilder private var title: some View {
		if let folder {
			HStack(spacing: 6) {
				Button {
					viewState.show(folder: nil)
				} label: {
					Text("Favorite Playlists")
						.foregroundStyle(.secondary)
				}
				.buttonStyle(.plain)
				ForEach(folderItems?.path(to: folder.id).dropLast() ?? []) { parent in
					Text("›")
						.foregroundStyle(.secondary)
					Button {
						viewState.show(folder: parent)
					} label: {
						Text(parent.name)
							.foregroundStyle(.secondary)
					}
					.buttonStyle(.plain)
				}
				Text("›")
					.foregroundStyle(.secondary)
				Text(folder.name)
				if !summaryDescription.isEmpty {
					Text(summaryDescription)
						.font(.system(size: 16, weight: .regular))
						.foregroundStyle(.secondary)
				}
			}
			.font(.serifHeading(size: 20, weight: .semibold))
			.lineLimit(1)
			.truncationMode(.tail)
		} else {
			CollectionTitleText(title: "Favorite Playlists", summaryDescription: summaryDescription)
		}
	}
	
	private func countText(folders: Int, playlists: Int) -> String {
		let playlistText = "\(playlists) \(playlists == 1 ? "Playlist" : "Playlists")"
		guard folders > 0 else {
			return playlistText
		}
		return "\(folders) \(folders == 1 ? "Folder" : "Folders"), \(playlistText)"
	}
	
	private func filteredFolders(_ folders: [PlaylistFolder]) -> [PlaylistFolder] {
		let query = filter.trimmedSearchText
		guard !query.isEmpty else { return folders }
		return folders.filter { $0.name.localizedCaseInsensitiveContains(query) }
	}
	
	private func filteredPlaylists(_ playlists: [Playlist]) -> [Playlist] {
		playlists.filter { filter.matches($0, isOffline: { offline.isPlaylistOffline(playlist: $0) }) }
	}
	
	private func sorted(_ playlists: [Playlist]) -> [Playlist] {
		playlists.sortedPlaylists(by: sortingState.favoritePlaylistSorting).reversed(sortingState.favoritePlaylistReversed)
	}
}

struct FavoriteAlbums: View {
	let session: Session
	let player: Player
	
	@Environment(ViewState.self) private var viewState
	@Environment(SortingState.self) private var sortingState
	@Environment(Offline.self) private var offline
	@Environment(\.columnIndex) private var columnIndex
	
	@State private var filter = AlbumFilter()
	@State private var displayedAlbums: [Album] = []
	
	private var allAlbums: [Album] {
		viewState.view(at: columnIndex)?.albums ?? []
	}
	
	private func updateDisplayedAlbums() {
		let base: [Album]
		if filter.hasActiveFilters {
			base = allAlbums.filter { filter.matches($0, isOffline: { offline.isAlbumOffline(album: $0) }) }
		} else {
			base = allAlbums
		}
		displayedAlbums = base
			.sortedAlbums(by: sortingState.favoriteAlbumSorting)
			.reversed(sortingState.favoriteAlbumReversed)
	}
	
	private var summaryDescription: String {
		let sortTitle = albumSortOptions.first { $0.value == sortingState.favoriteAlbumSorting }?.title
		return CollectionSummaryBuilder.description(
			sortTitle: sortTitle,
			sortReversed: sortingState.favoriteAlbumReversed,
			filterParts: filter.summaryParts
		)
	}
	
	var body: some View {
		@Bindable var sortingState = sortingState
		
		VStack(spacing: 0) {
			CollectionControlBar(
				title: "Favorite Albums",
				summaryDescription: summaryDescription,
				subtitle: viewState.view(at: columnIndex)?.albums != nil ? CollectionSummaryBuilder.countSubtitle(filteredCount: displayedAlbums.count, totalCount: allAlbums.count, singular: "Album", plural: "Albums") : nil,
				filterText: $filter.searchText,
				searchPlaceholder: "Filter albums or artists…",
				hasActiveFilters: filter.hasActiveFilters,
				onResetFilters: { filter.reset() }
			) {
				AlbumFilterColumns(
					filter: $filter,
					sortSelection: $sortingState.favoriteAlbumSorting,
					sortOptions: albumSortOptions,
					sortReversed: $sortingState.favoriteAlbumReversed
				)
			}
			.onAppear {
				updateDisplayedAlbums()
			}
			.onChange(of: CollectionChangeKey(count: allAlbums.count, firstId: allAlbums.first?.id, lastId: allAlbums.last?.id, loadingState: viewState.view(at: columnIndex)?.loadingState)) { _, _ in
				updateDisplayedAlbums()
			}
			.onChange(of: filter) { _, _ in
				updateDisplayedAlbums()
			}
			.onChange(of: sortingState.favoriteAlbumSorting) { _, _ in
				updateDisplayedAlbums()
			}
			.onChange(of: sortingState.favoriteAlbumReversed) { _, _ in
				updateDisplayedAlbums()
			}
			
			ScrollView {
				VStack(alignment: .leading) {
					if viewState.view(at: columnIndex)?.albums != nil {
						AlbumGrid(albums: displayedAlbums, showArtists: true, session: session, player: player)
					}
					Spacer(minLength: 0)
				}
				.columnContentPadding()
			}
		}
	}
}

struct FavoriteTracks: View {
	let session: Session
	let player: Player
	
	@Environment(ViewState.self) private var viewState
	@Environment(SortingState.self) private var sortingState
	@Environment(Offline.self) private var offline
	@Environment(\.columnIndex) private var columnIndex
	
	@AppStorage("SaveFavoritesOffline") private var saveFavoritesOffline = false
	@State private var filter = TrackFilter()
	@State private var displayedTracks: [Track] = []
	
	private var allTracks: [Track] {
		viewState.view(at: columnIndex)?.tracks ?? []
	}
	
	private func updateDisplayedTracks() {
		let base: [Track]
		if filter.hasActiveFilters {
			base = allTracks.filter { filter.matches($0, isOffline: { offline.isTrackOffline(track: $0) }) }
		} else {
			base = allTracks
		}
		displayedTracks = base
			.sortedTracks(by: sortingState.favoriteTrackSorting)
			.reversed(sortingState.favoriteTrackReversed)
	}
	
	private var summaryDescription: String {
		let sortTitle = trackSortOptions.first { $0.value == sortingState.favoriteTrackSorting }?.title
		return CollectionSummaryBuilder.description(
			sortTitle: sortTitle,
			sortReversed: sortingState.favoriteTrackReversed,
			filterParts: filter.summaryParts
		)
	}
	
	var body: some View {
		@Bindable var sortingState = sortingState
		
		VStack(spacing: 0) {
			CollectionControlBar(
				title: "Favorite Tracks",
				summaryDescription: summaryDescription,
				subtitle: viewState.view(at: columnIndex)?.tracks != nil ? CollectionSummaryBuilder.countSubtitle(filteredCount: displayedTracks.count, totalCount: allTracks.count, singular: "Track", plural: "Tracks") : nil,
				filterText: $filter.searchText,
				searchPlaceholder: "Filter tracks, artists, or albums…",
				hasActiveFilters: filter.hasActiveFilters,
				showsGridSizeSlider: false,
				onResetFilters: { filter.reset() }
			) {
				Button {
					logger.debug("\(saveFavoritesOffline ? "Remove from Offline" : "Add to Offline")")
					saveFavoritesOffline.toggle()
					offline.asyncSyncFavoriteTracks()
					viewState.refreshCurrentView()
				} label: {
					Text(saveFavoritesOffline ? "Offline" : "Save Offline")
						.font(.system(size: 12))
						.foregroundStyle(.secondary)
						.lineLimit(1)
						.fixedSize(horizontal: true, vertical: false)
						.accessibilityLabel("Available Offline")
						.accessibilityAddTraits(saveFavoritesOffline ? .isSelected : [])
				}
				.buttonStyle(.plain)
				.help("Keep Favorite Tracks Offline")
			} filterColumns: {
				TrackFilterColumns(
					filter: $filter,
					sortSelection: $sortingState.favoriteTrackSorting,
					sortOptions: trackSortOptions,
					sortReversed: $sortingState.favoriteTrackReversed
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
			.onChange(of: sortingState.favoriteTrackSorting) { _, _ in
				updateDisplayedTracks()
			}
			.onChange(of: sortingState.favoriteTrackReversed) { _, _ in
				updateDisplayedTracks()
			}
			
			ScrollView {
				VStack(alignment: .leading) {
					if viewState.view(at: columnIndex)?.tracks != nil {
						TrackList(tracks: displayedTracks,
								  showCover: true, showAlbumTrackNumber: false,
								  showArtist: true, showAlbum: true, playlist: nil,
								  session: session, player: player)
					}
					Spacer(minLength: 0)
				}
				.columnContentPadding()
			}
		}
	}
}

struct FavoriteVideos: View {
	let session: Session
	let player: Player
	
	@Environment(ViewState.self) private var viewState
	@Environment(SortingState.self) private var sortingState
	@Environment(Offline.self) private var offline
	@Environment(\.columnIndex) private var columnIndex
	
	@State private var filter = VideoFilter()
	
	private var allVideos: [Video] {
		viewState.view(at: columnIndex)?.videos ?? []
	}
	
	private var filteredVideos: [Video] {
		allVideos
			.filter { filter.matches($0, isOffline: { offline.isVideoOffline(video: $0) }) }
			.sortedVideos(by: sortingState.favoriteVideoSorting)
			.reversed(sortingState.favoriteVideoReversed)
	}
	
	private var summaryDescription: String {
		let sortTitle = videoSortOptions.first { $0.value == sortingState.favoriteVideoSorting }?.title
		return CollectionSummaryBuilder.description(
			sortTitle: sortTitle,
			sortReversed: sortingState.favoriteVideoReversed,
			filterParts: filter.summaryParts
		)
	}
	
	var body: some View {
		@Bindable var sortingState = sortingState
		let videos = filteredVideos
		
		VStack(spacing: 0) {
			CollectionControlBar(
				title: "Favorite Videos",
				summaryDescription: summaryDescription,
				subtitle: viewState.view(at: columnIndex)?.videos != nil ? CollectionSummaryBuilder.countSubtitle(filteredCount: videos.count, totalCount: allVideos.count, singular: "Video", plural: "Videos") : nil,
				filterText: $filter.searchText,
				searchPlaceholder: "Filter videos or artists…",
				hasActiveFilters: filter.hasActiveFilters,
				onResetFilters: { filter.reset() }
			) {
				VideoFilterColumns(
					filter: $filter,
					sortSelection: $sortingState.favoriteVideoSorting,
					sortOptions: videoSortOptions,
					sortReversed: $sortingState.favoriteVideoReversed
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

struct FavoriteArtists: View {
	let session: Session
	let player: Player
	
	@Environment(ViewState.self) private var viewState
	@Environment(SortingState.self) private var sortingState
	@Environment(\.columnIndex) private var columnIndex
	
	@State private var filterText = ""
	
	private var allArtists: [Artist] {
		viewState.view(at: columnIndex)?.artists ?? []
	}
	
	private var trimmedQuery: String {
		filterText.trimmingCharacters(in: .whitespacesAndNewlines)
	}
	
	private var filteredArtists: [Artist] {
		let matching = trimmedQuery.isEmpty ? allArtists : allArtists.filter {
			$0.name.localizedCaseInsensitiveContains(trimmedQuery)
		}
		return matching.sortedArtists(by: sortingState.favoriteArtistSorting).reversed(sortingState.favoriteArtistReversed)
	}
	
	private var summaryDescription: String {
		let sortTitle = artistSortOptions.first { $0.value == sortingState.favoriteArtistSorting }?.title
		let filterParts = trimmedQuery.isEmpty ? [] : ["matching “\(trimmedQuery)”"]
		return CollectionSummaryBuilder.description(
			sortTitle: sortTitle,
			sortReversed: sortingState.favoriteArtistReversed,
			filterParts: filterParts
		)
	}
	
	var body: some View {
		@Bindable var sortingState = sortingState
		let artists = filteredArtists
		
		VStack(spacing: 0) {
			CollectionControlBar(
				title: "Favorite Artists",
				summaryDescription: summaryDescription,
				subtitle: viewState.view(at: columnIndex)?.artists != nil ? CollectionSummaryBuilder.countSubtitle(filteredCount: artists.count, totalCount: allArtists.count, singular: "Artist", plural: "Artists") : nil,
				filterText: $filterText,
				searchPlaceholder: "Filter artists…",
				hasActiveFilters: !trimmedQuery.isEmpty,
				onResetFilters: { filterText = "" }
			) {
				ArtistFilterColumns(
					sortSelection: $sortingState.favoriteArtistSorting,
					sortOptions: artistSortOptions,
					sortReversed: $sortingState.favoriteArtistReversed
				)
			}
			
			ScrollView {
				VStack(alignment: .leading) {
					if viewState.view(at: columnIndex)?.artists != nil {
						ArtistGrid(artists: artists, session: session, player: player)
					}
					Spacer(minLength: 0)
				}
				.columnContentPadding()
			}
		}
	}
}

/// Lightweight O(1) trigger for `.onChange` on large track/album arrays so SwiftUI does not deep-diff thousands of elements on every stack update.
struct CollectionChangeKey: Equatable {
	let count: Int
	let firstId: Int?
	let lastId: Int?
	let loadingState: LoadingState?
}
