//
//  VideoContextMenu.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 01.08.20.
//  Copyright © 2020 Melvin Gundlach. All rights reserved.
//

import SwiftUI
import TidalSwiftLib
import OSLog

private let logger = Logger(category: "VideoContextMenu")

struct VideoContextMenu: View {
	let video: Video
	/// Only set when showing one of the user's playlists
	var indexInPlaylist: Int? = nil
	var playlist: Playlist? = nil
	let session: Session
	let player: Player
	
	@Environment(ViewState.self) private var viewState
	@Environment(Offline.self) private var offline
	@Environment(FavoritesState.self) private var favoritesState
	@Environment(PlaylistEditingValues.self) private var playlistEditingValues
	@Environment(\.columnID) private var columnID
	
	private var isOffline: Bool {
		offline.isVideoOffline(video: video)
	}
	
	var body: some View {
		Group {
			if video.streamReady {
				Button {
					#if canImport(AppKit)
					Task {
						await player.play(video: video)
					}
					#else
					logger.debug("Coming soon")
					#endif
				} label: {
					Text("Play")
				}
			} else {
				Text("Video not available")
					.italic()
			}
			Divider()
			if video.artists[0].name != "Various Artists" {
				Group {
					ForEach(video.artists) { artist in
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
				if !favoritesState.contains(video: video) {
					Button {
						logger.debug("Add to Favorites")
						favoritesState.add(video: video)
					} label: {
						Text("Add to Library")
					}
				}
				if video.streamReady {
					Button {
						logger.debug("Add \(video.title) to Playlist")
						playlistEditingValues.items = [.video(video)]
						playlistEditingValues.showAddTracksModal = true
					} label: {
						Text("Add to Playlist…")
					}
				}
				// The videos of offline playlists stay offline with their playlist
				if video.streamReady && !isOffline {
					Divider()
					Button {
						logger.debug("Add to Offline")
						offline.add(video: video)
					} label: {
						Text("Download")
					}
				}
				#if canImport(AppKit)
				if video.streamReady {
					Divider()
					if let imagegUrl = video.imageUrl(session: session, resolution: 1280) {
						Button {
							logger.debug("Preview Image")
							let controller = ImageWindowController(
								imageUrl: imagegUrl,
								title: video.title
							)
							controller.window?.title = video.title
							controller.showWindow(nil)
						} label: {
							Text("Preview Image")
						}
					}
				}
				#endif
			}
			// Removing comes last, in a section of its own
			let removesFromPlaylist = indexInPlaylist != nil && playlist != nil
			let removesDownload = video.streamReady && offline.isVideoOfflineOnItsOwn(video: video)
			let removesFromLibrary = favoritesState.contains(video: video)
			if removesFromPlaylist || removesDownload || removesFromLibrary {
				Divider()
				if let indexInPlaylist, let playlist {
					Button(role: .destructive) {
						logger.debug("Remove \(video.title) from Playlist")
						playlistEditingValues.items = [.video(video)]
						playlistEditingValues.indexToRemove = indexInPlaylist
						playlistEditingValues.playlist = playlist
						playlistEditingValues.showRemoveTracksModal = true
					} label: {
						DestructiveLabel("Remove from Playlist…", systemImage: "trash")
					}
				}
				if removesDownload {
					RemovalButton("Remove Download", systemImage: "trash", confirming: "Remove the Download of “\(video.title)”?", message: "It’s deleted from this Mac.") {
						logger.debug("Remove from Offline")
						offline.remove(video: video)
						viewState.refreshCurrentView()
					}
				}
				if removesFromLibrary {
					RemovalButton("Remove from Library", systemImage: "trash", confirming: "Remove “\(video.title)” from Your Library?") {
						logger.debug("Remove from Favorites")
						favoritesState.remove(video: video)
					}
				}
			}
		}
	}
}
