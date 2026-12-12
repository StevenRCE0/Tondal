//
//  MixContextMenu.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 01.08.20.
//  Copyright © 2020 Melvin Gundlach. All rights reserved.
//

import SwiftUI

struct MixContextMenu: View {
	let mix: MediaMix
	let player: Player
	
	@Environment(PlaylistEditingValues.self) private var playlistEditingValues
	@Environment(AccountBrowser.self) private var browser
	@Environment(\.collectionSelection) private var selection
	
	var body: some View {
		if let batch = selection?.batch(of: MediaMix.self, including: mix.collectionKey) {
			MixBatchMenu(mixes: batch, player: player)
		} else {
			itemMenu
		}
	}
	
	@ViewBuilder
	private var itemMenu: some View {
		QueueButtons { player.add(mixes: [mix], $0) }
		if browser.canEditPlaylists {
			Divider()
			Button("Add to Playlist…") {
				Task {
					if let tracks = try? await browser.service.mixTracks(mix.id) {
						playlistEditingValues.addToPlaylist(tracks: tracks)
					}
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
	let mixes: [MediaMix]
	let player: Player
	
	@Environment(PlaylistEditingValues.self) private var playlistEditingValues
	@Environment(AccountBrowser.self) private var browser
	
	var body: some View {
		Section("\(mixes.count) Mixes") {
			QueueButtons { player.add(mixes: mixes, $0) }
		}
		if browser.canEditPlaylists {
			Divider()
			Button("Add to Playlist…") {
				Task {
					var tracks: [MediaTrack] = []
					for mix in mixes {
						tracks += (try? await browser.service.mixTracks(mix.id)) ?? []
					}
					guard !tracks.isEmpty else { return }
					playlistEditingValues.addToPlaylist(tracks: tracks)
				}
			}
		}
	}
}
