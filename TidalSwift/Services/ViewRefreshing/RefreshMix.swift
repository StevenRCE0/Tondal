//
//  RefreshMix.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 01.08.20.
//  Copyright © 2020 Melvin Gundlach. All rights reserved.
//

import Foundation
import TidalSwiftLib

extension ViewState {
	func mix() {
		guard var view = stack.last else {
			return
		}
		guard let mixId = view.mix?.id else {
			view.loadingState = .error
			replaceColumn(with: view)
			return
		}
		
		view.tracks = cache.mixTracks[mixId]
		view.loadingState = .loading
		replaceColumn(with: view)
		
		let columnID = view.id
		startRefresh(of: columnID) { [self] in
			await refreshMix(columnID: columnID)
		}
	}
	
	private func refreshMix(columnID: String) async {
		// Its own column, as others may have opened after it meanwhile
		guard var view = self.view(id: columnID) else {
			return
		}
		
		guard let mix = view.mix else {
			return
		}
		
		let tracks = await session.mixPlaylistTracks(mixId: mix.id)
		
		guard !Task.isCancelled else { return }
		if tracks != nil {
			view.tracks = tracks
			view.loadingState = .successful
			cache.mixTracks[mix.id] = tracks
		} else {
			if let mixId = view.mix?.id {
				view.tracks = cache.mixTracks[mixId]
			}
			view.loadingState = .error
		}
		
		replaceColumn(with: view)
	}
}
