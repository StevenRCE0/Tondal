//
//  PlaylistConfirmations.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 01.08.20.
//  Copyright © 2020 Melvin Gundlach. All rights reserved.
//

import SwiftUI
import TidalSwiftLib
import OSLog

private let logger = Logger(category: "PlaylistConfirmations")

struct PlaylistConfirmations: ViewModifier {
	let session: Session
	@Bindable var playlistEditingValues: PlaylistEditingValues
	let viewState: ViewState
	
	@Environment(LibraryState.self) private var library
	@Environment(Offline.self) private var offline
	
	func body(content: Content) -> some View {
		content
			.confirmationDialog(
				Text("Delete “\(playlistEditingValues.playlist?.title ?? "")”?"),
				isPresented: $playlistEditingValues.showDeleteModal,
				titleVisibility: .visible,
				presenting: playlistEditingValues.playlist
			) { playlist in
				Button("Delete Playlist", role: .destructive) {
					logger.debug("Delete \(playlist.title)")
					library.delete(playlist: playlist)
				}
				Button("Cancel", role: .cancel) {}
			} message: { _ in
				Text("This deletes the playlist from your Tidal account.")
			}
			.confirmationDialog(
				Text("Remove “\(playlistEditingValues.items.first?.title ?? "")” from “\(playlistEditingValues.playlist?.title ?? "")”?"),
				isPresented: $playlistEditingValues.showRemoveTracksModal,
				titleVisibility: .visible,
				presenting: playlistEditingValues.playlist
			) { playlist in
				Button("Remove from Playlist", role: .destructive) {
					remove(at: playlistEditingValues.indexToRemove, from: playlist)
				}
				Button("Cancel", role: .cancel) {}
			}
			.confirmationDialog(
				Text("Delete “\(playlistEditingValues.folderToDelete?.name ?? "")”?"),
				isPresented: isPresented(\.folderToDelete),
				titleVisibility: .visible,
				presenting: playlistEditingValues.folderToDelete
			) { folder in
				Button("Delete Folder", role: .destructive) {
					delete(folder)
				}
				Button("Cancel", role: .cancel) {}
			} message: { _ in
				Text("Its playlists and folders move to the top level.")
			}
			.alert(
				Text(playlistEditingValues.removal?.title ?? ""),
				isPresented: isPresented(\.removal),
				presenting: playlistEditingValues.removal
			) { removal in
				Button(removal.actionTitle, role: .destructive, action: removal.action)
				Button("Cancel", role: .cancel) {}
			} message: { removal in
				if let message = removal.message {
					Text(message)
				}
			}
			.alert(
				Text(playlistEditingValues.failedChange ?? ""),
				isPresented: isPresented(\.failedChange)
			) {
				Button("OK", role: .cancel) {}
			} message: {
				Text("Tidal didn't accept the change. Try again later.")
			}
	}
	
	private func isPresented<Value>(_ keyPath: ReferenceWritableKeyPath<PlaylistEditingValues, Value?>) -> Binding<Bool> {
		Binding(
			get: { playlistEditingValues[keyPath: keyPath] != nil },
			set: { if !$0 { playlistEditingValues[keyPath: keyPath] = nil } }
		)
	}
	
	private func remove(at index: Int?, from playlist: Playlist) {
		guard let index else { return }
		Task {
			logger.debug("Remove index \(index) from \(playlist.title)")
			if await playlist.removeItem(atIndex: index, session: session) {
				offline.syncPlaylist(playlist)
				viewState.refreshCurrentView()
			} else {
				logger.error("Tidal didn't remove index \(index) from \(playlist.title)")
				playlistEditingValues.failedChange = "Couldn't Remove from Playlist"
			}
		}
	}
	
	private func delete(_ folder: PlaylistFolder) {
		Task {
			if await viewState.deleteFolder(folder) {
				leave(folder)
			} else {
				logger.error("Tidal didn't delete a folder")
				playlistEditingValues.failedChange = "Couldn't Delete Folder"
			}
		}
	}
	
	private func leave(_ folder: PlaylistFolder) {
		guard viewState.stack.last?.viewType == .playlistFolder else {
			return
		}
		let openFolders = viewState.stack.compactMap { $0.viewType == .playlistFolder ? $0.folder?.id : nil }
		if openFolders.contains(folder.id) {
			viewState.show(folder: nil)
		}
	}
}
