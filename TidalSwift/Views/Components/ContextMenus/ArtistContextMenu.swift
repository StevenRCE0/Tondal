//
//  ArtistContextMenu.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 01.08.20.
//  Copyright © 2020 Melvin Gundlach. All rights reserved.
//

import SwiftUI
import TidalSwiftLib

struct ArtistContextMenu: View {
	let artist: Artist
	let session: Session
	let player: Player
	
	@Environment(ViewState.self) private var viewState
	@Environment(Offline.self) private var offline
	@Environment(LibraryState.self) private var library
	@Environment(\.collectionSelection) private var selection
	
	var body: some View {
		if let batch = selection?.batch(of: Artist.self, including: artist.collectionKey) {
			ArtistBatchMenu(artists: batch, player: player)
		} else {
			itemMenu
		}
	}
	
	@ViewBuilder
	private var itemMenu: some View {
		QueueButtons { player.add(artist: artist, $0) }
		Divider()
		if !library.contains(artist: artist) {
			Button("Add to Library") {
				library.add(artist: artist)
			}
			Divider()
		}
		Button("Download all Albums") {
			Task {
				guard let albums = await session.artistAlbums(artistId: artist.id) else { return }
				for album in albums where !offline.isAlbumOffline(album: album) {
					await offline.add(album: album)
				}
			}
		}
		Divider()
		RadioButton(player: player) { await artist.radio(session: session) }
		ShowImageButton("Picture", url: artist.pictureUrl(session: session, resolution: 750), windowTitle: artist.name)
		#if canImport(AppKit)
		Button("Bio") {
			let controller = ResizableWindowControllerFactory.create(rootView:
				ArtistBioView(session: session, artist: artist)
					.environment(viewState)
			)
			controller.window?.title = "Bio – \(artist.name)"
			controller.showWindow(nil)
		}
		#endif
		CopyURLButton(url: artist.url)
		if library.contains(artist: artist) {
			Divider()
			RemovalButton.library(artist.name) {
				library.remove(artist: artist)
			}
		}
	}
}

struct ArtistBatchMenu: View {
	let artists: [Artist]
	let player: Player
	
	@Environment(LibraryState.self) private var library
	
	var body: some View {
		Section("\(artists.count) Artists") {
			QueueButtons { player.add(artists: artists, $0) }
		}
		Divider()
		LibraryButtons(
			adding: artists.filter { !library.contains(artist: $0) },
			add: library.add(artist:)
		)
		RemovalButtons(
			kind: "Artists",
			removeFromLibrary: artists.filter { library.contains(artist: $0) }
				.action(library.remove(artist:))
		)
	}
}
