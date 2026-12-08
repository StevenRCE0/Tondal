//
//  FavoritesListEditing.swift
//  TidalSwift
//

import Foundation
import TidalSwiftLib

/// The favorites lists, as `FavoritesState` observes them in its database.
/// They go into the cache and into every open column of them, not only the last one.
extension ViewState {
	func favoritesChanged(tracks: [Track]) {
		cache.favoriteTracks = tracks
		showCachedList(\.favoriteTracks, in: \.tracks, of: [.favoriteTracks])
	}
	
	func favoritesChanged(albums: [Album]) {
		cache.favoriteAlbums = albums
		showCachedList(\.favoriteAlbums, in: \.albums, of: [.favoriteAlbums])
	}
	
	func favoritesChanged(artists: [Artist]) {
		cache.favoriteArtists = artists
		showCachedList(\.favoriteArtists, in: \.artists, of: [.favoriteArtists])
	}
	
	func favoritesChanged(videos: [Video]) {
		cache.favoriteVideos = videos
		showCachedList(\.favoriteVideos, in: \.videos, of: [.favoriteVideos])
	}
	
	func favoritesChanged(playlists: [Playlist]) {
		cache.favoritePlaylists = playlists
		showCachedList(\.favoritePlaylists, in: \.playlists, of: [.favoritePlaylists, .playlistFolder])
		showPlaylistFolders()
	}
	
	/// Puts a new playlist into its folder, before the favorites observation shows it
	/// - Parameter folderId: Nil for the root
	func playlistCreated(_ playlist: Playlist, in folderId: String?) {
		guard var items = cache.loadedPlaylistFolderItems ?? cache.playlistFolderItems,
			  items.folderId(ofPlaylist: playlist.uuid) == nil else { return }
		items.insert(.playlist(playlist, folderId: folderId, addedAt: .now), at: 0)
		cache.loadedPlaylistFolderItems = items
		showPlaylistFolders()
	}
	
	/// The folders as Tidal had them, with the favorite playlists as the database has them:
	/// removed ones taken out, and new ones at the root unless they're in a folder already
	func showPlaylistFolders() {
		// Ones restored from before the loaded folders were kept apart
		cache.playlistFolderItems = (cache.loadedPlaylistFolderItems ?? cache.playlistFolderItems).map { loaded in
			guard let playlists = cache.favoritePlaylists else { return loaded }
			let uuids = Set(playlists.map(\.uuid))
			var items = loaded.filter { item in
				if case let .playlist(playlist, _, _) = item { uuids.contains(playlist.uuid) } else { true }
			}
			let present = Set(items.playlists.map(\.uuid))
			let new = playlists.filter { !present.contains($0.uuid) }
			items.insert(contentsOf: new.map { .playlist($0, folderId: nil, addedAt: nil) }, at: 0)
			return items
		}
		showCachedList(\.playlistFolderItems, in: \.folderItems, of: [.favoritePlaylists, .playlistFolder])
	}
	
	private func showCachedList<Item: Equatable>(
		_ list: KeyPath<ViewCache, [Item]?>,
		in viewList: WritableKeyPath<TidalSwiftView, [Item]?>,
		of viewTypes: Set<ViewType>
	) {
		let items = cache[keyPath: list]
		var newStack = stack
		var changed = false
		for index in newStack.indices where viewTypes.contains(newStack[index].viewType) && newStack[index][keyPath: viewList] != items {
			newStack[index][keyPath: viewList] = items
			changed = true
		}
		if changed {
			stack = newStack
		}
	}
}
