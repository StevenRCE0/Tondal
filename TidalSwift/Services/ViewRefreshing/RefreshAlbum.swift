//
//  RefreshAlbum.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 01.08.20.
//  Copyright © 2020 Melvin Gundlach. All rights reserved.
//

import Foundation
import OSLog

private let logger = Logger(category: "RefreshAlbum")

extension ViewState {
	func album() {
		guard var view = stack.last else {
			return
		}
		guard let album = stack.last?.album else {
			view.loadingState = .error
			replaceColumn(with: view)
			return
		}
		
		view.tracks = cache.albumTracks[album.id]
		view.loadingState = .loading
		replaceColumn(with: view)
		
		let columnID = view.id
		startRefresh(of: columnID) { [self] in
			await refreshAlbum(columnID: columnID)
		}
	}
	
	func refreshAlbum(columnID: String) async {
		// Its own column, as others may have opened after it meanwhile
		guard var view = self.view(id: columnID) else {
			return
		}
		
		guard let album = view.album else {
			guard !Task.isCancelled else { return }
			view.loadingState = .error
			replaceColumn(with: view)
			return
		}
		
		// Offline, only a download can show it, so the requests aren't left to time out first
		guard NetworkStatus.shared.isConnected || offline == nil else {
			view.loadingState = .error
			view.tracks = await offline?.getTracks(forAlbum: album.id)
			guard !Task.isCancelled else { return }
			replaceColumn(with: view)
			return
		}
		
		if album.releaseDate == nil {
			logger.debug("Album incomplete. Loading complete album: \(album.title)")
			if let tAlbum = try? await service.album(album.id) {
				guard !Task.isCancelled else { return }
				view.album = tAlbum
			}
		}
		
		view.tracks = try? await service.albumTracks(album.id)
		
		if view.tracks != nil {
			guard !Task.isCancelled else { return }
			view.loadingState = .successful
			cache.albumTracks[album.id] = view.tracks
		} else {
			view.loadingState = .error
			view.tracks = await offline?.getTracks(forAlbum: album.id)
		}
		
		guard !Task.isCancelled else { return }
		replaceColumn(with: view)
	}
}
