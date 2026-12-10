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
			add: favoritesState.add(track:)
		)
		let streamable = tracks.filter(\.streamReady)
		if !streamable.isEmpty {
			Button("Add to Playlist…") {
				playlistEditingValues.set(tracks: streamable)
				playlistEditingValues.showAddTracksModal = true
			}
		}
		RemovalButtons(
			kind: "Tracks",
			removeFromLibrary: tracks.filter { favoritesState.contains(track: $0) }
				.action(favoritesState.remove(track:))
		)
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
			add: { favoritesState.add(album: $0) }
		)
		if !available.isEmpty {
			Button("Add to Playlist…") {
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
			DownloadButtons(
				adding: available.filter { !offline.isAlbumOffline(album: $0) },
				add: { await offline.add(album: $0) }
			)
		}
		RemovalButtons(
			kind: "Albums",
			removeDownloads: available.filter { offline.isAlbumOffline(album: $0) }
				.action({ await offline.remove(album: $0) }, then: viewState.refreshCurrentView),
			removeFromLibrary: albums.filter { favoritesState.contains(album: $0) }
				.action(favoritesState.remove(album:))
		)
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
			add: favoritesState.add(playlist:)
		)
		Button("Add to Playlist…") {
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
		DownloadButtons(
			adding: playlists.filter { !offline.isPlaylistOffline(playlist: $0) },
			add: { await offline.add(playlist: $0) }
		)
		RemovalButtons(
			kind: "Playlists",
			removeDownloads: playlists.filter { offline.isPlaylistOffline(playlist: $0) }
				.action({ await offline.remove(playlist: $0) }, then: viewState.refreshCurrentView),
			removeFromLibrary: others.filter { favoritesState.contains(playlist: $0) }
				.action(favoritesState.remove(playlist:))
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
			add: favoritesState.add(artist:)
		)
		RemovalButtons(
			kind: "Artists",
			removeFromLibrary: artists.filter { favoritesState.contains(artist: $0) }
				.action(favoritesState.remove(artist:))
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
		Button("Add to Playlist…") {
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
		Group {
			Button("Play", systemImage: "play") {
				add(.now)
			}
			Button("Add Next", systemImage: "text.line.first.and.arrowtriangle.forward") {
				add(.next)
			}
			Button("Add Last", systemImage: "text.line.last.and.arrowtriangle.forward") {
				add(.last)
			}
		}
		// macOS menus show only the title otherwise
		.labelStyle(.titleAndIcon)
	}
}

/// Adds the items not in the library yet, shown only when there are any. Removing is in `RemovalButtons`.
private struct LibraryButtons<Item>: View {
	let adding: [Item]
	let add: (Item) -> Void
	
	var body: some View {
		if !adding.isEmpty {
			Button("Add to Library") {
				adding.forEach(add)
			}
		}
	}
}

/// Downloads the items not downloaded yet, in a section of its own, shown only when there are any.
/// Removing downloads is in `RemovalButtons`.
private struct DownloadButtons<Item>: View {
	let adding: [Item]
	let add: (Item) async -> Void
	
	var body: some View {
		if !adding.isEmpty {
			Divider()
			Button("Download") {
				Task {
					for item in adding {
						await add(item)
					}
				}
			}
		}
	}
}

/// Removing downloads and removing from the library, which come last, in a section of their own, and ask first.
/// Each is shown only when it has something to remove.
private struct RemovalButtons: View {
	/// What the selection holds, like "Tracks", for the alerts
	let kind: String
	var removeDownloads: (() async -> Void)? = nil
	var removeFromLibrary: (() -> Void)? = nil
	
	var body: some View {
		if removeDownloads != nil || removeFromLibrary != nil {
			Divider()
			if let removeDownloads {
				RemovalButton(
					"Remove Download",
					systemImage: "trash",
					confirming: "Remove the Downloads of the Selected \(kind)?",
					message: "They’re deleted from this Mac."
				) {
					Task {
						await removeDownloads()
					}
				}
			}
			if let removeFromLibrary {
				RemovalButton(
					"Remove from Library",
					systemImage: "trash",
					confirming: "Remove the Selected \(kind) from Your Library?",
					action: removeFromLibrary
				)
			}
		}
	}
}

extension Array {
	/// Does `each` for all the items, or nil when there are none
	fileprivate func action(_ each: @escaping (Element) -> Void) -> (() -> Void)? {
		isEmpty ? nil : { forEach(each) }
	}
	
	/// Does `each` for all the items in turn and then `then`, or nil when there are none
	fileprivate func action(
		_ each: @escaping (Element) async -> Void,
		then: @escaping () -> Void
	) -> (() async -> Void)? {
		isEmpty ? nil : {
			for item in self {
				await each(item)
			}
			then()
		}
	}
}
