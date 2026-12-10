//
//  TrackContextMenu.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 01.08.20.
//  Copyright © 2020 Melvin Gundlach. All rights reserved.
//

import SwiftUI
import TidalSwiftLib
import OSLog

private let logger = Logger(category: "TrackContextMenu")

struct TrackContextMenu: View {
	let track: Track
	let indexInPlaylist: Int? // This having a value implies TrackList is User Playlist
	let playlist: Playlist?
	/// Its row's key in its track list, whose selection the menu acts on when the row is one of several selected
	let collectionKey: String?
	let session: Session
	let player: Player
	
	@Environment(ViewState.self) private var viewState
	@Environment(PlaylistEditingValues.self) private var playlistEditingValues
	@Environment(FavoritesState.self) private var favoritesState
	@Environment(\.columnID) private var columnID
	@Environment(\.collectionSelection) private var selection
	
	init(
		track: Track,
		indexInPlaylist: Int? = nil,
		playlist: Playlist? = nil,
		collectionKey: String? = nil,
		session: Session,
		player: Player
	) {
		self.track = track
		self.collectionKey = collectionKey
		self.session = session
		self.player = player
		self.indexInPlaylist = indexInPlaylist
		self.playlist = playlist
	}
	
	var body: some View {
		// When it's one of several selected, the menu acts on all of them
		if let collectionKey, let batch = selection?.batch(of: Track.self, including: collectionKey) {
			TrackBatchMenu(tracks: batch, player: player)
		} else {
			itemMenu
		}
	}
	
	@ViewBuilder
	private var itemMenu: some View {
		Group {
			Group {
				if track.isPlayable {
					Button {
						player.add(track: track, .now)
					} label: {
						Text("Add Now")
					}
					Button {
						player.add(track: track, .next)
					} label: {
						Text("Add Next")
					}
					Button {
						player.add(track: track, .last)
					} label: {
						Text("Add Last")
					}
				} else {
					Text("Track not available")
						.italic()
				}
			}
			Divider()
			Group {
				if track.artists[0].name != "Various Artists" {
					ForEach(track.artists) { artist in
						Button {
							viewState.navigate(to: [.artist(id: artist.id, artist: artist)], from: columnID)
						} label: {
							Text("Go to \(artist.name)")
						}
					}
					Divider()
				}
				Button {
					viewState.navigate(to: [.album(id: track.album.id, album: track.album)], from: columnID)
				} label: {
					Text("Go to Album")
				}
			}
			Divider()
			Group {
				if !favoritesState.contains(track: track) {
					Button {
						logger.debug("Add to Favorites")
						favoritesState.add(track: track)
					} label: {
						Text("Add to Library")
					}
				}
				if track.streamReady {
					Button {
						logger.debug("Add \(track.title) to Playlist")
						playlistEditingValues.set(tracks: [track])
						playlistEditingValues.showAddTracksModal = true
					} label: {
						Text("Add to Playlist…")
					}
				}
				Divider()
				if track.isPlayable {
					Button {
						Task {
							logger.debug("Radio")
							if let radioTracks = await track.radio(session: session) {
								player.add(tracks: radioTracks, .now)
							}
						}
					} label: {
						Text("Radio")
					}
					#if canImport(AppKit)
					if let coverUrl = track.album.getCoverUrl(session: session, resolution: 1280) {
						Button {
							logger.debug("Cover")
							let title = "\(track.title) – \(track.album.title)"
							let controller = ImageWindowController(
								imageUrl: coverUrl,
								title: title
							)
							controller.window?.title = title
							controller.showWindow(nil)
						} label: {
							Text("Cover")
						}
					}
					#endif
					Button {
						logger.debug("Share Track")
						Pasteboard.copy(string: track.url.tidalShareUrl.absoluteString)
					} label: {
						Text("Copy URL")
					}
				}
			}
			// Removing comes last, in a section of its own
			if indexInPlaylist != nil || favoritesState.contains(track: track) {
				Divider()
				if indexInPlaylist != nil {
					Button(role: .destructive) {
						logger.debug("Remove \(track.title) from Playlist")
						playlistEditingValues.set(tracks: [track])
						playlistEditingValues.indexToRemove = indexInPlaylist
						playlistEditingValues.playlist = playlist
						playlistEditingValues.showRemoveTracksModal = true
					} label: {
						Text("Remove from Playlist…")
					}
				}
				if favoritesState.contains(track: track) {
					Button(role: .destructive) {
						logger.debug("Remove from Favorites")
						favoritesState.remove(track: track)
					} label: {
						Text("Remove from Library")
					}
				}
			}
		}
	}
}
