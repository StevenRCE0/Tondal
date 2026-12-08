//
//  RefreshFavoriteVideos.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 01.08.20.
//  Copyright © 2020 Melvin Gundlach. All rights reserved.
//

import Foundation
import TidalSwiftLib

extension ViewState {
	func favoriteVideos() {
		var view = TidalSwiftView(viewType: .favoriteVideos)
		view.videos = cache.favoriteVideos
		view.loadingState = .loading
		replaceCurrentView(with: view)
		
		refreshTask?.cancel()
		refreshTask = Task { [self] in
			await refreshFavoriteVideos()
		}
	}
	
	/// Loads them into the library, whose observation shows them
	private func refreshFavoriteVideos() async {
		let loaded = await favoritesState?.load(.video) ?? false
		guard !Task.isCancelled else { return }
		var view = TidalSwiftView(viewType: .favoriteVideos)
		view.videos = cache.favoriteVideos
		view.loadingState = loaded ? .successful : .error
		replaceCurrentView(with: view)
	}
}
