//
//  MixContextMenu.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 01.08.20.
//  Copyright © 2020 Melvin Gundlach. All rights reserved.
//

import SwiftUI
import TidalSwiftLib

struct MixContextMenu: View {
	let mix: MixesItem
	let session: Session
	let player: Player
	
	@Environment(PlaylistEditingValues.self) private var playlistEditingValues
	@Environment(\.collectionSelection) private var selection
	
	var body: some View {
		if let batch = selection?.batch(of: MixesItem.self, including: mix.collectionKey) {
			MixBatchMenu(mixes: batch, session: session, player: player)
		} else {
			itemMenu
		}
	}
	
	@ViewBuilder
	private var itemMenu: some View {
		QueueButtons { when in
			Task {
				if let tracks = await session.mixPlaylistTracks(mixId: mix.id) {
					player.add(tracks: tracks, when)
				}
			}
		}
		Divider()
		Button("Add to Playlist…") {
			Task {
				if let tracks = await session.mixPlaylistTracks(mixId: mix.id) {
					playlistEditingValues.addToPlaylist(tracks: tracks)
				}
			}
		}
		#if canImport(AppKit)
		Divider()
		Button("Image") {
			let controller = ResizableWindowControllerFactory.create(rootView: MixImage(mix: mix, highResolutionImages: true), width: 640, height: 640)
			controller.window?.title = mix.title
			controller.showWindow(nil)
		}
		#endif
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
				playlistEditingValues.addToPlaylist(tracks: tracks)
			}
		}
	}
}
