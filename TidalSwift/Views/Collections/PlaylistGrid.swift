//
//  PlaylistGrid.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 21.08.19.
//  Copyright © 2019 Melvin Gundlach. All rights reserved.
//

import SwiftUI
import TidalSwiftLib

struct PlaylistGrid: View {
	/// Shown before the playlists
	var folders: [PlaylistFolder] = []
	let playlists: [Playlist]
	let session: Session
	let player: Player
	
	@Environment(ViewState.self) private var viewState
	@Environment(\.columnID) private var columnID
	
	var body: some View {
		CollectionGrid(navigation: .playlists(playlists, after: folders.count, in: viewState, from: columnID)) {
			ForEach(folders) { folder in
				PlaylistFolderGridItem(folder: folder)
			}
			ForEach(playlists) { playlist in
				PlaylistGridItem(playlist: playlist, session: session, player: player)
			}
		}
	}
}
