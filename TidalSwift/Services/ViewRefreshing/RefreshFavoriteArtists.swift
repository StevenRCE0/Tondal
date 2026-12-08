//
//  RefreshFavoriteArtists.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 01.08.20.
//  Copyright © 2020 Melvin Gundlach. All rights reserved.
//

import Foundation
import TidalSwiftLib

extension ViewState {
	func favoriteArtists() {
		var view = TidalSwiftView(viewType: .favoriteArtists)
		view.artists = cache.favoriteArtists
		view.loadingState = .loading
		replaceCurrentView(with: view)
		
		refreshTask?.cancel()
		refreshTask = Task { [self] in
			await refreshFavoriteArtists()
		}
	}
	
	/// Loads them into the library, whose observation shows them
	private func refreshFavoriteArtists() async {
		let loaded = await favoritesState?.load(.artist) ?? false
		guard !Task.isCancelled else { return }
		var view = TidalSwiftView(viewType: .favoriteArtists)
		view.artists = cache.favoriteArtists
		view.loadingState = loaded ? .successful : .error
		replaceCurrentView(with: view)
	}
}
