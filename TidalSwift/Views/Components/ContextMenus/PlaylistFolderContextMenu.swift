//
//  PlaylistFolderContextMenu.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 30.11.26.
//  Copyright © 2026 Melvin Gundlach. All rights reserved.
//

import SwiftUI
import TidalSwiftLib

struct PlaylistFolderContextMenu: View {
	let folder: PlaylistFolder
	
	@Environment(PlaylistEditingValues.self) private var playlistEditingValues
	
	var body: some View {
		Button {
			playlistEditingValues.folderSheet = .rename(folder)
		} label: {
			Text("Rename Folder…")
		}
		MoveToFolderMenu(item: .folder(folder))
		Divider()
		Button(role: .destructive) {
			playlistEditingValues.folderToDelete = folder
		} label: {
			DestructiveLabel("Delete Folder…", systemImage: "trash")
		}
	}
}
