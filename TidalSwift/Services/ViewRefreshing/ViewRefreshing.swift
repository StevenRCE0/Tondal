//
//  ViewRefreshing.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 26.11.19.
//  Copyright © 2019 Melvin Gundlach. All rights reserved.
//

import Foundation
import TidalSwiftLib
import OSLog

private let logger = Logger(category: "ViewRefreshing")

extension ViewState {
	/// Reloads the last column. A refresh of it still running is replaced.
	func refreshCurrentView() {
		switch stack.last?.viewType {
		case .search:
			search()
		
		case .newReleases:
			newReleases()
		case .myMixes:
			myMixes()
		
		case .favoriteArtists:
			favoriteArtists()
		case .favoriteAlbums:
			favoriteAlbums()
		case .favoritePlaylists, .playlistFolder:
			favoritePlaylists()
		case .favoriteTracks:
			favoriteTracks()
		case .favoriteVideos:
			favoriteVideos()
		
		case .artist:
			artist()
		case .album:
			album()
		case .playlist:
			playlist()
		case .mix:
			mix()
		case .track:
			doNothing()
		
		case nil:
			doNothing()
		}
	}
	
	/// Writes a column's loaded content to it, wherever it is among the columns, as others may have opened after it.
	/// Only if it changed, and not once the column is closed. Also updates the column in the history.
	func replaceColumn(with view: TidalSwiftView) {
		guard let index = stack.lastIndex(where: { $0.id == view.id }) else {
			logger.debug("replaceColumn(): \(view.viewType.rawValue) isn't shown anymore, so it's not replaced")
			return
		}
		let current = stack[index]
		if current.loadingState == view.loadingState,
		   current.tracks?.count == view.tracks?.count,
		   current.albums?.count == view.albums?.count,
		   current.playlistItems?.count == view.playlistItems?.count,
		   view == current {
			logger.debug("replaceColumn(): Fetched View \(view.viewType.rawValue) is exactly the same, so it's not replaced")
			return
		}
		stack[index] = view
		if let historyIndex = history.lastIndex(where: { $0.id == view.id }) {
			history[historyIndex] = view
		} else if !history.isEmpty, index == stack.count - 1 {
			addToHistory(view)
		}
	}
	
	private func doNothing() {
		logger.debug("ViewState doNothing(): \(self.stack.last?.viewType.rawValue ?? "nil")")
	}
}
