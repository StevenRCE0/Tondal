//
//  PlaylistContextMenu.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 01.08.20.
//  Copyright © 2020 Melvin Gundlach. All rights reserved.
//

import SwiftUI
import TidalSwiftLib

struct PlaylistContextMenu: View {
	let playlist: Playlist
	let session: Session
	let player: Player
	
	@Environment(ViewState.self) private var viewState
	@Environment(PlaylistEditingValues.self) private var playlistEditingValues
	@Environment(Offline.self) private var offline
	@Environment(LibraryState.self) private var library
	@Environment(\.collectionSelection) private var selection
	@Environment(\.columnID) private var columnID
	
	private var isOffline: Bool {
		offline.isPlaylistOffline(playlist: playlist)
	}
	
	var body: some View {
		if let batch = selection?.batch(of: Playlist.self, including: playlist.collectionKey) {
			PlaylistBatchMenu(playlists: batch, session: session, player: player)
		} else {
			itemMenu
		}
	}
	
	@ViewBuilder
	private var itemMenu: some View {
		let isMine = playlist.creator.id == session.userId
		QueueButtons { player.add(playlist: playlist, $0) }
		Divider()
		if isMine {
			Button("Edit Playlist…") {
				playlistEditingValues.playlistToEdit = playlist.uuid
				viewState.navigate(to: [.playlist(uuid: playlist.uuid, playlist: playlist)], from: columnID)
			}
		} else if !library.contains(playlist: playlist) {
			Button("Add to Library") {
				library.add(playlist: playlist)
			}
		}
		Button("Add to Playlist…") {
			Task {
				if let items = await session.playlistItems(playlistId: playlist.uuid) {
					playlistEditingValues.addToPlaylist(items: items)
				}
			}
		}
		MoveToFolderMenu(item: .playlist(playlist, folderId: nil, addedAt: nil))
		if !isOffline {
			Divider()
			Button("Download") {
				Task {
					await offline.add(playlist: playlist)
					viewState.refreshCurrentView()
				}
			}
		}
		Divider()
		ShowImageButton("Image", url: playlist.imageUrl(session: session, resolution: 750), windowTitle: playlist.title)
		CopyURLButton(url: playlist.url)
		let removesFromLibrary = !isMine && library.contains(playlist: playlist)
		if isOffline || isMine || removesFromLibrary {
			Divider()
			if isOffline {
				RemovalButton.download(of: playlist.title) {
					Task {
						await offline.remove(playlist: playlist)
						viewState.refreshCurrentView()
					}
				}
			}
			if isMine {
				Button(role: .destructive) {
					playlistEditingValues.playlist = playlist
					playlistEditingValues.showDeleteModal = true
				} label: {
					DestructiveLabel("Delete Playlist…", systemImage: "trash")
				}
			}
			if removesFromLibrary {
				RemovalButton.library(playlist.title) {
					library.remove(playlist: playlist)
				}
			}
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
	@Environment(LibraryState.self) private var library
	
	var body: some View {
		Section("\(playlists.count) Playlists") {
			QueueButtons { player.add(playlists: playlists, $0) }
		}
		Divider()
		let others = playlists.filter { $0.creator.id != session.userId }
		LibraryButtons(
			adding: others.filter { !library.contains(playlist: $0) },
			add: library.add(playlist:)
		)
		Button("Add to Playlist…") {
			Task {
				var items: [PlaylistItem] = []
				for playlist in playlists {
					items += await session.playlistItems(playlistId: playlist.uuid) ?? []
				}
				guard !items.isEmpty else { return }
				playlistEditingValues.addToPlaylist(items: items)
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
			removeFromLibrary: others.filter { library.contains(playlist: $0) }
				.action(library.remove(playlist:))
		)
	}
}
