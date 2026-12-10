//
//  PlaylistFolderSheetView.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 30.11.26.
//  Copyright © 2026 Melvin Gundlach. All rights reserved.
//

import SwiftUI
import TidalSwiftLib
import OSLog

private let logger = Logger(category: "PlaylistFolderSheetView")

/// Creating or renaming a folder, or creating a playlist in one. Stays open if Tidal rejects the change.
/// Deleting a folder asks in a confirmation dialog instead, see `PlaylistConfirmations`.
struct PlaylistFolderSheetView: View {
	let sheet: PlaylistFolderSheet
	let playlistEditingValues: PlaylistEditingValues
	let viewState: ViewState
	@Environment(FavoritesState.self) private var favoritesState
	
	@State private var name: String = ""
	@State private var playlistDescription: String = ""
	@State private var isWorking = false
	@State private var failed = false
	
	var body: some View {
		VStack {
			switch sheet {
			case .newFolder:
				Text("New Folder")
				TextField("Folder Name", text: $name)
			case .newPlaylist:
				Text("New Playlist")
				TextField("Playlist Name", text: $name)
				TextField("Optional Playlist Description", text: $playlistDescription)
			case let .rename(folder):
				Text("Rename \(folder.name)")
				TextField("Folder Name", text: $name)
					.onAppear {
						name = folder.name
					}
			}
			if failed {
				Text("Tidal didn't accept the change.")
					.foregroundStyle(.red)
			}
			HStack {
				Button {
					playlistEditingValues.folderSheet = nil
				} label: {
					Text("Cancel")
				}
				.keyboardShortcut(.cancelAction)
				Button {
					Task {
						await perform()
					}
				} label: {
					Text(actionTitle)
				}
				.keyboardShortcut(.defaultAction)
				.disabled(isWorking || name.trimmingCharacters(in: .whitespaces).isEmpty)
			}
		}
		.padding()
		.frame(minWidth: 300)
	}
	
	private var actionTitle: String {
		switch sheet {
		case .newFolder, .newPlaylist: "Create"
		case .rename: "Rename"
		}
	}
	
	private func perform() async {
		isWorking = true
		failed = false
		let trimmedName = name.trimmingCharacters(in: .whitespaces)
		let success: Bool
		switch sheet {
		case let .newFolder(parentId, moving):
			if let folder = await viewState.createFolder(name: trimmedName, in: parentId) {
				if let moving {
					// The folder exists anyway, so the sheet closes
					await viewState.move(moving, to: folder.id)
				}
				success = true
			} else {
				success = false
			}
		case let .newPlaylist(folderId):
			success = await viewState.createPlaylist(title: trimmedName, description: playlistDescription, in: folderId) { playlist in
				favoritesState.playlistCreated(playlist, in: folderId)
			} != nil
		case let .rename(folder):
			success = await viewState.renameFolder(folder, to: trimmedName)
		}
		isWorking = false
		if success {
			playlistEditingValues.folderSheet = nil
		} else {
			logger.error("Tidal rejected the change to the folders")
			failed = true
		}
	}
}
