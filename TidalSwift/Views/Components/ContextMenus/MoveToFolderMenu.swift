//
//  MoveToFolderMenu.swift
//  TidalSwift
//

import SwiftUI
import TidalSwiftLib

struct MoveToFolderMenu: View {
	let item: PlaylistFolderItem
	
	@Environment(ViewState.self) private var viewState
	@Environment(PlaylistEditingValues.self) private var playlistEditingValues
	
	private var currentFolderId: String?? {
		switch item {
		case let .playlist(playlist, _, _):
			viewState.cache.playlistFolderItems?.folderId(ofPlaylist: playlist.uuid)
		case let .folder(folder):
			.some(folder.parentId)
		}
	}
	
	var body: some View {
		if let items = viewState.cache.playlistFolderItems, let currentFolderId {
			Menu {
				Button {
					move(to: nil)
				} label: {
					Text("Top Level")
				}
				.disabled(currentFolderId == nil)
				FolderMenuLevel(items: items, parentId: nil, currentFolderId: currentFolderId, movingFolderId: movingFolderId, move: move)
				Divider()
				Button {
					playlistEditingValues.folderSheet = .newFolder(parentId: nil, moving: item)
				} label: {
					Text("New Folder…")
				}
			} label: {
				Text("Move to Folder")
			}
		}
	}
	
	private var movingFolderId: String? {
		if case let .folder(folder) = item { folder.id } else { nil }
	}
	
	private func move(to folderId: String?) {
		Task {
			await viewState.move(item, to: folderId)
		}
	}
}

struct FolderMenuLevel: View {
	let items: [PlaylistFolderItem]
	let parentId: String?
	let currentFolderId: String?
	let movingFolderId: String?
	let move: (String?) -> Void
	
	var body: some View {
		ForEach(items.folders(in: parentId).filter { $0.id != movingFolderId }) { folder in
			let subfolders = items.folders(in: folder.id).filter { $0.id != movingFolderId }
			if subfolders.isEmpty {
				Button {
					move(folder.id)
				} label: {
					Text(folder.name)
				}
				.disabled(folder.id == currentFolderId)
			} else {
				Menu {
					Button {
						move(folder.id)
					} label: {
						Text("Into \(folder.name)")
					}
					.disabled(folder.id == currentFolderId)
					Divider()
					FolderMenuLevel(items: items, parentId: folder.id, currentFolderId: currentFolderId, movingFolderId: movingFolderId, move: move)
				} label: {
					Text(folder.name)
				}
			}
		}
	}
}
