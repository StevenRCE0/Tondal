//
//  BatchContextMenus.swift
//  TidalSwift
//

import SwiftUI
import TidalSwiftLib

// The context menus for several selected items, which their items' menus show instead when one of them is right-clicked.
// They offer what makes sense for all of them at once: playing, the library, playlists and downloads.
// What's about one item, like going to its artist, its cover or its URL, is left out.

struct TrackBatchMenu: View {
	let tracks: [Track]
	let player: Player
	
	@Environment(PlaylistEditingValues.self) private var playlistEditingValues
	@Environment(FavoritesState.self) private var favoritesState
	
	var body: some View {
		let playable = tracks.filter(\.isPlayable)
		Section("\(tracks.count) Tracks") {
			if playable.isEmpty {
				Text("Tracks not available")
					.italic()
			} else {
				QueueButtons { player.add(tracks: playable, $0) }
			}
		}
		Divider()
		LibraryButtons(
			adding: tracks.filter { !favoritesState.contains(track: $0) },
			removing: tracks.filter { favoritesState.contains(track: $0) },
			add: favoritesState.add(track:),
			remove: favoritesState.remove(track:)
		)
		let streamable = tracks.filter(\.streamReady)
		if !streamable.isEmpty {
			Button("Add to Playlist …") {
				playlistEditingValues.set(tracks: streamable)
				playlistEditingValues.showAddTracksModal = true
			}
		}
	}
}

struct AlbumBatchMenu: View {
	let albums: [Album]
	let session: Session
	let player: Player
	
	@Environment(ViewState.self) private var viewState
	@Environment(PlaylistEditingValues.self) private var playlistEditingValues
	@Environment(Offline.self) private var offline
	@Environment(FavoritesState.self) private var favoritesState
	
	var body: some View {
		let available = albums.filter { $0.streamReady ?? false }
		Section("\(albums.count) Albums") {
			if available.isEmpty {
				Text("Albums not available")
					.italic()
			} else {
				QueueButtons { player.add(albums: available, $0) }
			}
		}
		Divider()
		LibraryButtons(
			adding: albums.filter { !favoritesState.contains(album: $0) },
			removing: albums.filter { favoritesState.contains(album: $0) },
			add: { favoritesState.add(album: $0) },
			remove: favoritesState.remove(album:)
		)
		if !available.isEmpty {
			Button("Add to Playlist …") {
				Task {
					var tracks: [Track] = []
					for album in available {
						tracks += await session.albumTracks(albumId: album.id) ?? []
					}
					guard !tracks.isEmpty else { return }
					playlistEditingValues.set(tracks: tracks)
					playlistEditingValues.showAddTracksModal = true
				}
			}
			Divider()
			DownloadButtons(
				adding: available.filter { !offline.isAlbumOffline(album: $0) },
				removing: available.filter { offline.isAlbumOffline(album: $0) },
				add: { await offline.add(album: $0) },
				remove: { await offline.remove(album: $0) },
				afterRemoving: viewState.refreshCurrentView
			)
		}
	}
}

struct PlaylistBatchMenu: View {
	let playlists: [Playlist]
	let session: Session
	let player: Player
	
	@Environment(ViewState.self) private var viewState
	@Environment(PlaylistEditingValues.self) private var playlistEditingValues
	@Environment(Offline.self) private var offline
	@Environment(FavoritesState.self) private var favoritesState
	
	var body: some View {
		Section("\(playlists.count) Playlists") {
			QueueButtons { player.add(playlists: playlists, $0) }
		}
		Divider()
		// The user's own playlists are edited and deleted instead, one at a time
		let others = playlists.filter { $0.creator.id != session.userId }
		LibraryButtons(
			adding: others.filter { !favoritesState.contains(playlist: $0) },
			removing: others.filter { favoritesState.contains(playlist: $0) },
			add: favoritesState.add(playlist:),
			remove: favoritesState.remove(playlist:)
		)
		Button("Add to Playlist …") {
			Task {
				var items: [PlaylistItem] = []
				for playlist in playlists {
					items += await session.playlistItems(playlistId: playlist.uuid) ?? []
				}
				guard !items.isEmpty else { return }
				playlistEditingValues.items = items
				playlistEditingValues.showAddTracksModal = true
			}
		}
		Divider()
		DownloadButtons(
			adding: playlists.filter { !offline.isPlaylistOffline(playlist: $0) },
			removing: playlists.filter { offline.isPlaylistOffline(playlist: $0) },
			add: { await offline.add(playlist: $0) },
			remove: { await offline.remove(playlist: $0) },
			afterRemoving: viewState.refreshCurrentView
		)
	}
}

struct ArtistBatchMenu: View {
	let artists: [Artist]
	let player: Player
	
	@Environment(FavoritesState.self) private var favoritesState
	
	var body: some View {
		Section("\(artists.count) Artists") {
			QueueButtons { player.add(artists: artists, $0) }
		}
		Divider()
		LibraryButtons(
			adding: artists.filter { !favoritesState.contains(artist: $0) },
			removing: artists.filter { favoritesState.contains(artist: $0) },
			add: favoritesState.add(artist:),
			remove: favoritesState.remove(artist:)
		)
	}
}

struct MixBatchMenu: View {
	let mixes: [MixesItem]
	let session: Session
	let player: Player
	
	@Environment(PlaylistEditingValues.self) private var playlistEditingValues
	
	var body: some View {
		Section("\(mixes.count) Mixes") {
			QueueButtons { player.add(mixes: mixes, $0) }
		}
		Divider()
		Button("Add to Playlist …") {
			Task {
				var tracks: [Track] = []
				for mix in mixes {
					tracks += await session.mixPlaylistTracks(mixId: mix.id) ?? []
				}
				guard !tracks.isEmpty else { return }
				playlistEditingValues.set(tracks: tracks)
				playlistEditingValues.showAddTracksModal = true
			}
		}
	}
}

/// Add Now, Add Next and Add Last
private struct QueueButtons: View {
	let add: (Player.When) -> Void
	
	var body: some View {
		Button("Add Now") {
			add(.now)
		}
		Button("Add Next") {
			add(.next)
		}
		Button("Add Last") {
			add(.last)
		}
	}
}

/// Adds the items not in the library yet and removes those in it, each shown only when there are any
private struct LibraryButtons<Item>: View {
	let adding: [Item]
	let removing: [Item]
	let add: (Item) -> Void
	let remove: (Item) -> Void
	
	var body: some View {
		if !adding.isEmpty {
			Button("Add to Library") {
				adding.forEach(add)
			}
		}
		if !removing.isEmpty {
			Button("Remove from Library") {
				removing.forEach(remove)
			}
		}
	}
}

/// Downloads the items not downloaded yet and removes the downloads of the others, each shown only when there are any
private struct DownloadButtons<Item>: View {
	let adding: [Item]
	let removing: [Item]
	let add: (Item) async -> Void
	let remove: (Item) async -> Void
	let afterRemoving: () -> Void
	
	var body: some View {
		if !adding.isEmpty {
			Button("Download") {
				Task {
					for item in adding {
						await add(item)
					}
				}
			}
		}
		if !removing.isEmpty {
			Button("Remove Download") {
				Task {
					for item in removing {
						await remove(item)
					}
					afterRemoving()
				}
			}
		}
	}
}
