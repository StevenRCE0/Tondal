//
//  PlaylistContextMenu.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 01.08.20.
//  Copyright © 2020 Melvin Gundlach. All rights reserved.
//

import SwiftUI
import TidalSwiftLib
import OSLog

private let logger = Logger(category: "PlaylistContextMenu")

struct PlaylistContextMenu: View {
	let playlist: Playlist
	let session: Session
	let player: Player
	
	@Environment(ViewState.self) private var viewState
	@Environment(PlaylistEditingValues.self) private var playlistEditingValues
	@Environment(Offline.self) private var offline
	@Environment(FavoritesState.self) private var favoritesState
	@Environment(\.collectionSelection) private var selection
	
	/// Read when the menu is built, which a value loaded in .task would be too late for
	private var isOffline: Bool {
		offline.isPlaylistOffline(playlist: playlist)
	}
	
	var body: some View {
		// When it's one of several selected, the menu acts on all of them
		if let batch = selection?.batch(of: Playlist.self, including: playlist.collectionKey) {
			PlaylistBatchMenu(playlists: batch, session: session, player: player)
		} else {
			itemMenu
		}
	}
	
	@ViewBuilder
	private var itemMenu: some View {
		Group {
			Group{
				Button {
					player.add(playlist: playlist, .now)
				} label: {
					Label("Play", systemImage: "play")
                        .labelStyle(.titleOnly)
				}
				Button {
					player.add(playlist: playlist, .next)
				} label: {
					Label("Add Next", systemImage: "text.line.first.and.arrowtriangle.forward")
						.labelStyle(.titleAndIcon)
				}
				Button {
					player.add(playlist: playlist, .last)
				} label: {
					Label("Add Last", systemImage: "text.line.last.and.arrowtriangle.forward")
						.labelStyle(.titleAndIcon)
				}
			}
			Divider()
			Group {
				if playlist.creator.id == session.userId { // My playlist
					Button {
						logger.debug("Edit Playlist")
						playlistEditingValues.playlist = playlist
						playlistEditingValues.showEditModal = true
					} label: {
						Text("Edit Playlist…")
					}
				} else if !favoritesState.contains(playlist: playlist) {
					Button {
						logger.debug("Add to Favorites")
						favoritesState.add(playlist: playlist)
					} label: {
						Text("Add to Library")
					}
				}
				Button {
					Task {
						logger.debug("Add \(playlist.title) to Playlist")
						if let items = await session.playlistItems(playlistId: playlist.uuid) {
							playlistEditingValues.items = items
							playlistEditingValues.showAddTracksModal = true
						}
					}
				} label: {
					Text("Add to Playlist…")
				}
				MoveToFolderMenu(item: .playlist(playlist, folderId: nil, addedAt: nil))
			}
			if !isOffline {
				Divider()
				Button {
					Task {
						logger.debug("Add to Offline")
						await offline.add(playlist: playlist)
						viewState.refreshCurrentView()
					}
				} label: {
					Text("Download")
				}
			}
			Divider()
			Group {
				#if canImport(AppKit)
				if let imageUrl = playlist.imageUrl(session: session, resolution: 750) {
					Button {
						logger.debug("Image")
						let controller = ImageWindowController(
							imageUrl: imageUrl,
							title: playlist.title
						)
						controller.window?.title = playlist.title
						controller.showWindow(nil)
					} label: {
						Text("Image")
					}
				}
				#endif
				Button {
					logger.debug("Share Playlist")
					Pasteboard.copy(string: playlist.url.tidalShareUrl.absoluteString)
				} label: {
					Text("Copy URL")
				}
			}
			// Removing and deleting come last, in a section of their own
			let isMine = playlist.creator.id == session.userId
			let removesFromLibrary = !isMine && favoritesState.contains(playlist: playlist)
			if isOffline || isMine || removesFromLibrary {
				Divider()
				if isOffline {
					RemovalButton("Remove Download", systemImage: "trash", confirming: "Remove the Download of “\(playlist.title)”?", message: "It’s deleted from this Mac.") {
						Task {
							logger.debug("Remove from Offline")
							await offline.remove(playlist: playlist)
							viewState.refreshCurrentView()
						}
					}
				}
				if isMine {
					Button(role: .destructive) {
						logger.debug("Delete Playlist")
						playlistEditingValues.playlist = playlist
						playlistEditingValues.showDeleteModal = true
					} label: {
						DestructiveLabel("Delete Playlist…", systemImage: "trash")
					}
				}
				if removesFromLibrary {
					RemovalButton("Remove from Library", systemImage: "trash", confirming: "Remove “\(playlist.title)” from Your Library?") {
						logger.debug("Remove from Favorites")
						favoritesState.remove(playlist: playlist)
					}
				}
			}
		}
	}
}
