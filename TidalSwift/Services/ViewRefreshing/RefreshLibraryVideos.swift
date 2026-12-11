//
//  RefreshLibraryVideos.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 01.08.20.
//  Copyright © 2020 Melvin Gundlach. All rights reserved.
//

import Foundation
import TidalSwiftLib

extension ViewState {
	func libraryVideos() {
		var view = TidalSwiftView(viewType: .libraryVideos)
		view.videos = cache.libraryVideos
		view.loadingState = .loading
		replaceColumn(with: view)
		
		let columnID = view.id
		startRefresh(of: columnID) { [self] in
			await refreshLibraryVideos()
		}
	}
	
	/// Loads them into the library, whose observation shows them
	private func refreshLibraryVideos() async {
		let loaded = await library?.load(.video) ?? false
		guard !Task.isCancelled else { return }
		var view = TidalSwiftView(viewType: .libraryVideos)
		view.videos = cache.libraryVideos
		view.loadingState = loaded ? .successful : .error
		replaceColumn(with: view)
	}
}
