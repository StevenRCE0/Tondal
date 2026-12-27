//
//  RefreshLibraryPlaylists.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 01.08.20.
//  Copyright © 2020 Melvin Gundlach. All rights reserved.
//

import Foundation
import TidalSwiftLib

extension ViewState {
	/// The library's playlists, at the root or in the folder of the current view
	func libraryPlaylists() {
		let folder = stack.last?.viewType == .playlistFolder ? stack.last?.folder : nil
		let view = cachedLibraryPlaylistsView(folder: folder, loadingState: .loading)
		replaceColumn(with: view)
		
		startRefresh(of: view.id) { [self] in
			await refreshLibraryPlaylists(folder: folder)
		}
	}
	
	private func cachedLibraryPlaylistsView(folder: PlaylistFolder?, loadingState: LoadingState) -> TidalSwiftView {
		var view = TidalSwiftView(viewType: folder == nil ? .libraryPlaylists : .playlistFolder)
		// A renamed folder keeps its ID, so the view is still the same
		view.folder = folder.map { cache.playlistFolderItems?.folder(id: $0.id) ?? $0 }
		view.playlists = cache.libraryPlaylists
		view.folderItems = cache.playlistFolderItems
		view.loadingState = loadingState
		return view
	}
	
	private func refreshLibraryPlaylists(folder: PlaylistFolder?) async {
		let loaded = await loadPlaylistFolders()
		guard !Task.isCancelled else { return }
		replaceColumn(with: cachedLibraryPlaylistsView(folder: folder, loadingState: loaded ? .successful : .error))
	}
	
	/// Loads the library's playlists into the library, with their folders into the cache if possible.
	/// The library's observation then shows them.
	/// - Returns: Whether the playlists could be loaded
	@discardableResult
	func loadPlaylistFolders() async -> Bool {
		let confirmedBefore = library?.currentConfirmation ?? 0
		if let session, let folderItems = await session.playlistFolders.all() {
			let userId = await session.userId
			let items = await folderItems.mappedInBackground { $0.media(userId: userId) }
			cache.loadedPlaylistFolderItems = items
			showPlaylistFolders()
			await library?.store(playlistsIn: items, confirmedBefore: confirmedBefore)
			return true
		}
		cache.loadedPlaylistFolderItems = nil
		cache.playlistFolderItems = nil
		return await library?.load(.playlist) ?? false
	}
	
	/// Reloads the library's playlists after a change, and shows them if they're open
	func playlistFoldersChanged() async {
		await loadPlaylistFolders()
		if stack.last?.viewType == .libraryPlaylists || stack.last?.viewType == .playlistFolder {
			let folder = stack.last?.viewType == .playlistFolder ? stack.last?.folder : nil
			replaceColumn(with: cachedLibraryPlaylistsView(folder: folder, loadingState: .successful))
		}
	}
}
