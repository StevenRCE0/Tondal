//
//  RefreshLibraryTracks.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 01.08.20.
//  Copyright © 2020 Melvin Gundlach. All rights reserved.
//

import Foundation
import TidalSwiftLib

extension ViewState {
	func libraryTracks() {
		var view = TidalSwiftView(viewType: .libraryTracks)
		view.tracks = cache.libraryTracks
		view.loadingState = .loading
		replaceColumn(with: view)
		
		let columnID = view.id
		startRefresh(of: columnID) { [self] in
			await refreshLibraryTracks()
		}
	}
	
	/// Loads them into the library, whose observation shows them
	private func refreshLibraryTracks() async {
		let loaded = await library?.load(.track) ?? false
		guard !Task.isCancelled else { return }
		var view = TidalSwiftView(viewType: .libraryTracks)
		view.tracks = cache.libraryTracks
		view.loadingState = loaded ? .successful : .error
		replaceColumn(with: view)
	}
}
