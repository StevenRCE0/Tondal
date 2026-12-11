//
//  RefreshLibraryArtists.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 01.08.20.
//  Copyright © 2020 Melvin Gundlach. All rights reserved.
//

import Foundation
import TidalSwiftLib

extension ViewState {
	func libraryArtists() {
		var view = TidalSwiftView(viewType: .libraryArtists)
		view.artists = cache.libraryArtists
		view.loadingState = .loading
		replaceColumn(with: view)
		
		let columnID = view.id
		startRefresh(of: columnID) { [self] in
			await refreshLibraryArtists()
		}
	}
	
	/// Loads them into the library, whose observation shows them
	private func refreshLibraryArtists() async {
		let loaded = await library?.load(.artist) ?? false
		guard !Task.isCancelled else { return }
		var view = TidalSwiftView(viewType: .libraryArtists)
		view.artists = cache.libraryArtists
		view.loadingState = loaded ? .successful : .error
		replaceColumn(with: view)
	}
}
