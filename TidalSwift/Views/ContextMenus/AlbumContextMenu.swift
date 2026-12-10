//
//  AlbumContextMenu.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 01.08.20.
//  Copyright © 2020 Melvin Gundlach. All rights reserved.
//

import SwiftUI
import TidalSwiftLib
import OSLog

private let logger = Logger(category: "AlbumContextMenu")

struct AlbumContextMenu: View {
	let album: Album
	let session: Session
	let player: Player
	
	@Environment(ViewState.self) private var viewState
	@Environment(PlaylistEditingValues.self) private var playlistEditingValues
	@Environment(Offline.self) private var offline
	@Environment(FavoritesState.self) private var favoritesState
	@Environment(\.columnID) private var columnID
	@Environment(\.collectionSelection) private var selection
	
	/// Read when the menu is built, which a value loaded in .task would be too late for
	private var isOffline: Bool {
		offline.isAlbumOffline(album: album)
	}
	
	var body: some View {
		// When it's one of several selected, the menu acts on all of them
		if let batch = selection?.batch(of: Album.self, including: album.collectionKey) {
			AlbumBatchMenu(albums: batch, session: session, player: player)
		} else {
			itemMenu
		}
	}
	
	@ViewBuilder
	private var itemMenu: some View {
		Group {
			Group {
				if album.streamReady ?? false {
					Button {
						player.add(album: album, .now)
					} label: {
						Label("Play", systemImage: "play")
                            .labelStyle(.titleOnly)
					}
					Button {
						player.add(album: album, .next)
					} label: {
						Label("Add Next", systemImage: "text.line.first.and.arrowtriangle.forward")
							.labelStyle(.titleAndIcon)
					}
					Button {
						player.add(album: album, .last)
					} label: {
						Label("Add Last", systemImage: "text.line.last.and.arrowtriangle.forward")
							.labelStyle(.titleAndIcon)
					}
				} else {
					Text("Album not available")
						.italic()
				}
			}
			Divider()
			if let artists = album.artists, artists[0].name != "Various Artists" {
				Group {
					ForEach(album.artists!) { artist in
						Button {
							viewState.navigate(to: [.artist(id: artist.id, artist: artist)], from: columnID)
						} label: {
							Label("Go to \(artist.name)", systemImage: "music.mic")
								.labelStyle(.titleAndIcon)
						}
					}
				}
				Divider()
			}
			Group {
				if !favoritesState.contains(album: album) {
					Button {
						logger.debug("Add to Favorites")
						favoritesState.add(album: album)
					} label: {
						Text("Add to Library")
					}
				}
				if album.streamReady ?? false {
					Button {
						Task {
							logger.debug("Add \(album.title) to Playlist")
							if let tracks = await session.albumTracks(albumId: album.id) {
								playlistEditingValues.set(tracks: tracks)
								playlistEditingValues.showAddTracksModal = true
							}
						}
					} label: {
						Text("Add to Playlist…")
					}
					if !isOffline {
						Divider()
						Button {
							Task {
								logger.debug("Add to Offline")
								await offline.add(album: album)
							}
						} label: {
							Text("Download")
						}
					}
					Divider()
					#if canImport(AppKit)
					if let coverUrl = album.getCoverUrl(session: session, resolution: 1280) {
						Button {
							logger.debug("Cover")
							let controller = ImageWindowController(
								imageUrl: coverUrl,
								title: album.title
							)
							controller.window?.title = album.title
							controller.showWindow(nil)
						} label: {
							Text("Cover")
						}
					}
					#endif
					if let url = album.url {
						Button {
							logger.debug("Share")
							Pasteboard.copy(string: url.tidalShareUrl.absoluteString)
						} label: {
							Text("Copy URL")
						}
					}
				}
			}
			// Removing comes last, in a section of its own
			let removesDownload = (album.streamReady ?? false) && isOffline
			let removesFromLibrary = favoritesState.contains(album: album)
			if removesDownload || removesFromLibrary {
				Divider()
				if removesDownload {
					RemovalButton("Remove Download", systemImage: "trash", confirming: "Remove the Download of “\(album.title)”?", message: "It’s deleted from this Mac.") {
						Task {
							logger.debug("Remove from Offline")
							await offline.remove(album: album)
							viewState.refreshCurrentView()
						}
					}
				}
				if removesFromLibrary {
					RemovalButton("Remove from Library", systemImage: "trash", confirming: "Remove “\(album.title)” from Your Library?") {
						logger.debug("Remove from Favorites")
						favoritesState.remove(album: album)
					}
				}
			}
		}
	}
}
