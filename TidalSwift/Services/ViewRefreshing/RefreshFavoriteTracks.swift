//
//  RefreshFavoriteTracks.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 01.08.20.
//  Copyright © 2020 Melvin Gundlach. All rights reserved.
//

import Foundation
import TidalSwiftLib

extension ViewState {
	func favoriteTracks() {
		var view = TidalSwiftView(viewType: .favoriteTracks)
		view.tracks = cache.favoriteTracks
		view.loadingState = .loading
		replaceColumn(with: view)
		
		let columnID = view.id
		startRefresh(of: columnID) { [self] in
			await refreshFavoriteTracks()
		}
	}
	
	/// Loads them into the library, whose observation shows them
	private func refreshFavoriteTracks() async {
		let loaded = await favoritesState?.load(.track) ?? false
		guard !Task.isCancelled else { return }
		var view = TidalSwiftView(viewType: .favoriteTracks)
		view.tracks = cache.favoriteTracks
		view.loadingState = loaded ? .successful : .error
		replaceColumn(with: view)
	}
}
