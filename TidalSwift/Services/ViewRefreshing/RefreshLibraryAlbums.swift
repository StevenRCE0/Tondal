//
//  RefreshLibraryAlbums.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 01.08.20.
//  Copyright © 2020 Melvin Gundlach. All rights reserved.
//

import Foundation
import TidalSwiftLib

extension ViewState {
	func libraryAlbums() {
		var view = TidalSwiftView(viewType: .libraryAlbums)
		view.albums = cache.libraryAlbums
		view.loadingState = .loading
		replaceColumn(with: view)
		
		let columnID = view.id
		startRefresh(of: columnID) { [self] in
			await refreshLibraryAlbums()
		}
	}
	
	/// Loads them into the library, whose observation shows them
	private func refreshLibraryAlbums() async {
		let loaded = await library?.load(.album) ?? false
		guard !Task.isCancelled else { return }
		var view = TidalSwiftView(viewType: .libraryAlbums)
		view.albums = cache.libraryAlbums
		view.loadingState = loaded ? .successful : .error
		replaceColumn(with: view)
	}
}
