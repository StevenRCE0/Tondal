//
//  TrackContextMenu.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 01.08.20.
//  Copyright © 2020 Melvin Gundlach. All rights reserved.
//

import SwiftUI
import TidalSwiftLib

struct TrackContextMenu: View {
	let track: Track
	let indexInPlaylist: Int?
	let playlist: Playlist?
	let collectionKey: String?
	let session: Session
	let player: Player
	
	@Environment(ViewState.self) private var viewState
	@Environment(PlaylistEditingValues.self) private var playlistEditingValues
	@Environment(LibraryState.self) private var library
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
		if let collectionKey, let batch = selection?.batch(of: Track.self, including: collectionKey) {
			TrackBatchMenu(tracks: batch, player: player)
		} else {
			itemMenu
		}
	}
	
	@ViewBuilder
	private var itemMenu: some View {
		if track.isPlayable {
			QueueButtons { player.add(track: track, $0) }
		} else {
			Text("Track not available")
				.italic()
		}
		Divider()
		GoToArtistButtons(artists: track.artists)
		Button("Go to Album", systemImage: "square.stack") {
			viewState.navigate(to: [.album(id: track.album.id, album: track.album)], from: columnID)
		}
		.labelStyle(.titleAndIcon)
		Divider()
		if !library.contains(track: track) {
			Button("Add to Library") {
				library.add(track: track)
			}
		}
		if track.streamReady {
			Button("Add to Playlist…") {
				playlistEditingValues.addToPlaylist(tracks: [track])
			}
		}
		Divider()
		if track.isPlayable {
			RadioButton(player: player) { await track.radio(session: session) }
			ShowImageButton("Cover", url: track.album.getCoverUrl(session: session, resolution: 1280), windowTitle: "\(track.title) – \(track.album.title)")
			CopyURLButton(url: track.url)
		}
		if indexInPlaylist != nil || library.contains(track: track) {
			Divider()
			if let indexInPlaylist {
				Button(role: .destructive) {
					playlistEditingValues.removeFromPlaylist(.track(track), at: indexInPlaylist, of: playlist)
				} label: {
					DestructiveLabel("Remove from Playlist…", systemImage: "trash")
				}
			}
			if library.contains(track: track) {
				RemovalButton.library(track.title) {
					library.remove(track: track)
				}
			}
		}
	}
}

struct TrackBatchMenu: View {
	let tracks: [Track]
	let player: Player
	
	@Environment(PlaylistEditingValues.self) private var playlistEditingValues
	@Environment(LibraryState.self) private var library
	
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
			adding: tracks.filter { !library.contains(track: $0) },
			add: library.add(track:)
		)
		let streamable = tracks.filter(\.streamReady)
		if !streamable.isEmpty {
			Button("Add to Playlist…") {
				playlistEditingValues.addToPlaylist(tracks: streamable)
			}
		}
		RemovalButtons(
			kind: "Tracks",
			removeFromLibrary: tracks.filter { library.contains(track: $0) }
				.action(library.remove(track:))
		)
	}
}
