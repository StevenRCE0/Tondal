//
//  RefreshPlaylist.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 01.08.20.
//  Copyright © 2020 Melvin Gundlach. All rights reserved.
//

import Foundation

extension ViewState {
	func playlist() {
		guard var view = stack.last else {
			return
		}
		guard let playlist = stack.last?.playlist else {
			view.loadingState = .error
			replaceColumn(with: view)
			return
		}
		
		view.setPlaylistItems(cache.playlistItems[playlist.id])
		view.loadingState = .loading
		replaceColumn(with: view)
		
		let columnID = view.id
		startRefresh(of: columnID) { [self] in
			await refreshPlaylist(columnID: columnID)
		}
	}
	
	/// After a playlist changed, as edited or added to: loads the columns that show it again.
	/// - Parameters:
	///   - playlist: Its new details, like a new title or count, if known
	///   - items: Its items as they're expected to be now, shown until the load finishes
	func playlistChanged(id: MediaID, playlist: MediaPlaylist? = nil, items: [MediaPlaylistEntry]? = nil) {
		if let items {
			cache.playlistItems[id] = items
		}
		for column in stack where column.viewType == .playlist && column.playlist?.id == id {
			var view = column
			if let playlist {
				view.playlist = playlist
			}
			if let items {
				view.setPlaylistItems(items)
			}
			view.loadingState = .loading
			replaceColumn(with: view)
			let columnID = view.id
			startRefresh(of: columnID) { [self] in
				await refreshPlaylist(columnID: columnID)
			}
		}
	}

	func refreshPlaylist(columnID: String) async {
		// Its own column, as others may have opened after it meanwhile
		guard var view = self.view(id: columnID) else {
			return
		}
		
		guard let playlist = view.playlist else {
			guard !Task.isCancelled else { return }
			view.loadingState = .error
			replaceColumn(with: view)
			return
		}
		
		if NetworkStatus.shared.isConnected || offline == nil, let items = try? await service.playlistItems(playlist.id) {
			guard !Task.isCancelled else { return }
			view.setPlaylistItems(items)
			view.loadingState = .successful
			cache.playlistItems[playlist.id] = items
			offline?.syncPlaylist(playlist.id)
		} else {
			view.loadingState = .error
			view.setPlaylistItems(await offline?.getItems(forPlaylist: playlist.id))
		}
		
		guard !Task.isCancelled else { return }
		replaceColumn(with: view)
	}
}

extension TidalSwiftView {
	/// Also sets the tracks, for everything that only plays those
	mutating func setPlaylistItems(_ items: [MediaPlaylistEntry]?) {
		playlistItems = items
		tracks = items?.compactMap(\.item.track)
	}
}
