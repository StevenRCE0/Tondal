//
//  AlbumContextMenu.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 01.08.20.
//  Copyright © 2020 Melvin Gundlach. All rights reserved.
//

import SwiftUI
import TidalSwiftLib

struct AlbumContextMenu: View {
	let album: Album
	let session: Session
	let player: Player
	
	@Environment(ViewState.self) private var viewState
	@Environment(PlaylistEditingValues.self) private var playlistEditingValues
	@Environment(Offline.self) private var offline
	@Environment(LibraryState.self) private var library
	@Environment(\.collectionSelection) private var selection
	
	private var isOffline: Bool {
		offline.isAlbumOffline(album: album)
	}
	
	var body: some View {
		if let batch = selection?.batch(of: Album.self, including: album.collectionKey) {
			AlbumBatchMenu(albums: batch, session: session, player: player)
		} else {
			itemMenu
		}
	}
	
	@ViewBuilder
	private var itemMenu: some View {
		let isAvailable = album.streamReady ?? false
		if isAvailable {
			QueueButtons { player.add(album: album, $0) }
		} else {
			Text("Album not available")
				.italic()
		}
		Divider()
		GoToArtistButtons(artists: album.artists ?? [])
		if !library.contains(album: album) {
			Button("Add to Library") {
				library.add(album: album)
			}
		}
		if isAvailable {
			Button("Add to Playlist…") {
				Task {
					if let tracks = await session.albumTracks(albumId: album.id) {
						playlistEditingValues.addToPlaylist(tracks: tracks)
					}
				}
			}
			if !isOffline {
				Divider()
				Button("Download") {
					Task { await offline.add(album: album) }
				}
			}
			Divider()
			ShowImageButton("Cover", url: album.getCoverUrl(session: session, resolution: 1280), windowTitle: album.title)
			CopyURLButton(url: album.url)
		}
		let removesDownload = isAvailable && isOffline
		let removesFromLibrary = library.contains(album: album)
		if removesDownload || removesFromLibrary {
			Divider()
			if removesDownload {
				RemovalButton.download(of: album.title) {
					Task {
						await offline.remove(album: album)
						viewState.refreshCurrentView()
					}
				}
			}
			if removesFromLibrary {
				RemovalButton.library(album.title) {
					library.remove(album: album)
				}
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
	@Environment(LibraryState.self) private var library
	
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
			adding: albums.filter { !library.contains(album: $0) },
			add: { library.add(album: $0) }
		)
		if !available.isEmpty {
			Button("Add to Playlist…") {
				Task {
					var tracks: [Track] = []
					for album in available {
						tracks += await session.albumTracks(albumId: album.id) ?? []
					}
					guard !tracks.isEmpty else { return }
					playlistEditingValues.addToPlaylist(tracks: tracks)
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
			removeFromLibrary: albums.filter { library.contains(album: $0) }
				.action(library.remove(album:))
		)
	}
}
