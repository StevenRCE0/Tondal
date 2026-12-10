//
//  MixContextMenu.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 01.08.20.
//  Copyright © 2020 Melvin Gundlach. All rights reserved.
//

import SwiftUI
import TidalSwiftLib
import OSLog

private let logger = Logger(category: "MixContextMenu")

struct MixContextMenu: View {
	let mix: MixesItem
	let session: Session
	let player: Player
	
	@Environment(PlaylistEditingValues.self) private var playlistEditingValues
	@Environment(\.collectionSelection) private var selection
	
	var body: some View {
		// When it's one of several selected, the menu acts on all of them
		if let batch = selection?.batch(of: MixesItem.self, including: mix.collectionKey) {
			MixBatchMenu(mixes: batch, session: session, player: player)
		} else {
			itemMenu
		}
	}
	
	@ViewBuilder
	private var itemMenu: some View {
		Group {
			Button {
				Task {
					if let tracks = await session.mixPlaylistTracks(mixId: mix.id) {
						player.add(tracks: tracks, .now)
					}
				}
			} label: {
				Label("Play", systemImage: "play")
                    .labelStyle(.titleOnly)
			}
			Button {
				Task {
					if let tracks = await session.mixPlaylistTracks(mixId: mix.id) {
						player.add(tracks: tracks, .next)
					}
				}
			} label: {
				Label("Add Next", systemImage: "text.line.first.and.arrowtriangle.forward")
					.labelStyle(.titleAndIcon)
			}
			Button {
				Task {
					if let tracks = await session.mixPlaylistTracks(mixId: mix.id) {
						player.add(tracks: tracks, .last)
					}
				}
			} label: {
				Label("Add Last", systemImage: "text.line.last.and.arrowtriangle.forward")
					.labelStyle(.titleAndIcon)
			}
			Divider()
			Button {
				Task {
					logger.debug("Add \(mix.title) to Playlist")
					if let tracks = await session.mixPlaylistTracks(mixId: mix.id) {
						playlistEditingValues.set(tracks: tracks)
						playlistEditingValues.showAddTracksModal = true
					}
				}
			} label: {
				Text("Add to Playlist…")
			}
			#if canImport(AppKit)
			Divider()
			Button {
				logger.debug("Image")
				let controller = ResizableWindowControllerFactory.create(rootView: MixImage(mix: mix, highResolutionImages: true), width: 640, height: 640)
				controller.window?.title = mix.title
				controller.showWindow(nil)
			} label: {
				Text("Image")
			}
			#endif
		}
	}
}
