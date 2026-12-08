//
//  DeletePlaylistView.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 01.08.20.
//  Copyright © 2020 Melvin Gundlach. All rights reserved.
//

import SwiftUI
import TidalSwiftLib
import OSLog

private let logger = Logger(category: "DeletePlaylistView")

struct DeletePlaylistView: View {
	let session: Session
	@Environment(FavoritesState.self) private var favoritesState
	
	let playlistEditingValues: PlaylistEditingValues
	let viewState: ViewState
	
	var body: some View {
		VStack {
			if let playlist = playlistEditingValues.playlist {
				Text("Delete \(playlist.title)?")
				
				HStack {
					Button {
						logger.debug("Cancel")
						playlistEditingValues.showDeleteModal = false
					} label: {
						Text("Cancel")
					}
					Button {
						logger.debug("Delete \(playlist.title)")
						// Leaves the favorites right away, and comes back if Tidal refuses
						favoritesState.delete(playlist: playlist)
						playlistEditingValues.showDeleteModal = false
					} label: {
						Text("Delete")
					}
				}
			} else {
				Text("Missing Playlist")
			}
		}
		.padding()
	}
}
