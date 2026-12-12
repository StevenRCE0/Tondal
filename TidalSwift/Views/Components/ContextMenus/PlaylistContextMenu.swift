//
//  PlaylistContextMenu.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 01.08.20.
//  Copyright © 2020 Melvin Gundlach. All rights reserved.
//

import SwiftUI

struct PlaylistContextMenu: View {
	let playlist: MediaPlaylist
	let player: Player
	
	@Environment(ViewState.self) private var viewState
	@Environment(PlaylistEditingValues.self) private var playlistEditingValues
	@Environment(Offline.self) private var offline: Offline?
	@Environment(LibraryState.self) private var library
	@Environment(AccountBrowser.self) private var browser
	@Environment(\.collectionSelection) private var selection
	@Environment(\.columnID) private var columnID
	
	private var isOffline: Bool {
		offline?.isOffline(playlist: playlist.id) ?? false
	}
	
	var body: some View {
		if let batch = selection?.batch(of: MediaPlaylist.self, including: playlist.collectionKey) {
			PlaylistBatchMenu(playlists: batch, player: player)
		} else {
			itemMenu
		}
	}
	
	@ViewBuilder
	private var itemMenu: some View {
		let isMine = playlist.isOwnedByUser && browser.canEditPlaylists
		QueueButtons { player.add(playlist: playlist, $0) }
		Divider()
		if isMine {
			Button("Edit Playlist…") {
				playlistEditingValues.playlistToEdit = playlist.id
				viewState.navigate(to: [.playlist(playlist)], from: columnID)
			}
		} else if library.isEditable, !library.contains(playlist.id) {
			Button("Add to Library") {
				library.add(playlist: playlist)
			}
		}
		if browser.canEditPlaylists {
			Button("Add to Playlist…") {
				Task {
					if let items = try? await browser.service.playlistItems(playlist.id) {
						playlistEditingValues.addToPlaylist(items: items.map(\.item))
					}
				}
			}
		}
		MoveToFolderMenu(item: .playlist(playlist, folderId: nil, addedAt: nil))
		if let offline, !isOffline {
			Divider()
			Button("Download") {
				Task {
					await offline.add(playlist: playlist.id)
					viewState.refreshCurrentView()
				}
			}
		}
		Divider()
		ShowImageButton("Image", url: browser.artworkURL(playlist.artwork, size: 750), windowTitle: playlist.title)
		CopyURLButton(url: playlist.webURL)
		let removesFromLibrary = !isMine && library.isEditable && library.contains(playlist.id)
		if isOffline || isMine || removesFromLibrary {
			Divider()
			if isOffline, let offline {
				RemovalButton.download(of: playlist.title) {
					Task {
						await offline.remove(playlist: playlist.id)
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
	let playlists: [MediaPlaylist]
	let player: Player
	
	@Environment(ViewState.self) private var viewState
	@Environment(PlaylistEditingValues.self) private var playlistEditingValues
	@Environment(Offline.self) private var offline: Offline?
	@Environment(LibraryState.self) private var library
	@Environment(AccountBrowser.self) private var browser
	
	var body: some View {
		Section("\(playlists.count) Playlists") {
			QueueButtons { player.add(playlists: playlists, $0) }
		}
		Divider()
		let others = playlists.filter { !$0.isOwnedByUser }
		if library.isEditable {
			LibraryButtons(
				adding: others.filter { !library.contains($0.id) },
				add: library.add(playlist:)
			)
		}
		if browser.canEditPlaylists {
			Button("Add to Playlist…") {
				Task {
					var items: [MediaPlaylistItem] = []
					for playlist in playlists {
						items += (try? await browser.service.playlistItems(playlist.id))?.map(\.item) ?? []
					}
					guard !items.isEmpty else { return }
					playlistEditingValues.addToPlaylist(items: items)
				}
			}
		}
		if let offline {
			DownloadButtons(
				adding: playlists.filter { !offline.isOffline(playlist: $0.id) },
				add: { await offline.add(playlist: $0.id) }
			)
		}
		RemovalButtons(
			kind: "Playlists",
			removeDownloads: offline.flatMap { offline in
				playlists.filter { offline.isOffline(playlist: $0.id) }
					.action({ await offline.remove(playlist: $0.id) }, then: viewState.refreshCurrentView)
			},
			removeFromLibrary: library.isEditable ? others.filter { library.contains($0.id) }.action(library.remove(playlist:)) : nil
		)
	}
}
