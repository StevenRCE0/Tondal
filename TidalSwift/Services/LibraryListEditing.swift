import Foundation

/// The library lists, as `LibraryState` observes them in its database.
/// They go into the cache and into every open column of them, not only the last one.
extension ViewState {
	func libraryChanged(tracks: [MediaTrack]) {
		cache.libraryTracks = tracks
		showCachedList(\.libraryTracks, in: \.tracks, of: [.libraryTracks])
	}
	
	func libraryChanged(albums: [MediaAlbum]) {
		cache.libraryAlbums = albums
		showCachedList(\.libraryAlbums, in: \.albums, of: [.libraryAlbums])
	}
	
	func libraryChanged(artists: [MediaArtist]) {
		cache.libraryArtists = artists
		showCachedList(\.libraryArtists, in: \.artists, of: [.libraryArtists])
	}
	
	func libraryChanged(videos: [MediaVideo]) {
		cache.libraryVideos = videos
		showCachedList(\.libraryVideos, in: \.videos, of: [.libraryVideos])
	}
	
	func libraryChanged(playlists: [MediaPlaylist]) {
		cache.libraryPlaylists = playlists
		showCachedList(\.libraryPlaylists, in: \.playlists, of: [.libraryPlaylists, .playlistFolder])
		showPlaylistFolders()
	}
	
	/// Puts a new playlist into its folder, before the library observation shows it
	/// - Parameter folderId: Nil for the root
	func playlistCreated(_ playlist: MediaPlaylist, in folderId: String?) {
		guard var items = cache.loadedPlaylistFolderItems ?? cache.playlistFolderItems,
			  items.folderId(ofPlaylist: playlist.id) == nil else { return }
		items.insert(.playlist(playlist, folderId: folderId, addedAt: .now), at: 0)
		cache.loadedPlaylistFolderItems = items
		showPlaylistFolders()
	}
	
	/// The folders as Tidal had them, with the library's playlists as the database has them:
	/// removed ones taken out, and new ones at the root unless they're in a folder already
	func showPlaylistFolders() {
		// Ones restored from before the loaded folders were kept apart
		cache.playlistFolderItems = (cache.loadedPlaylistFolderItems ?? cache.playlistFolderItems).map { loaded in
			guard let playlists = cache.libraryPlaylists else { return loaded }
			let ids = Set(playlists.map(\.id))
			var items = loaded.filter { item in
				if case let .playlist(playlist, _, _) = item { ids.contains(playlist.id) } else { true }
			}
			let present = Set(items.playlists.map(\.id))
			let new = playlists.filter { !present.contains($0.id) }
			items.insert(contentsOf: new.map { .playlist($0, folderId: nil, addedAt: nil) }, at: 0)
			return items
		}
		showCachedList(\.playlistFolderItems, in: \.folderItems, of: [.libraryPlaylists, .playlistFolder])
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
