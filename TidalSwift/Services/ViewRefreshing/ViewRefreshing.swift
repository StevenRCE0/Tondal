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
	func refreshCurrentView() {
		refreshTask?.cancel()
		refreshTask = nil
		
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
		
		case .offlineAlbums:
			offlineAlbums()
		case .offlinePlaylists:
			offlinePlaylists()
		case .offlineTracks:
			offlineTracks()
		case .offlineVideos:
			offlineVideos()
		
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
	
	// Only replaces if actually different
	// Also replaces View in History
	func replaceCurrentView(with view: TidalSwiftView) {
		logger.debug("replaceCurrentView(): \(self.stack.last?.viewType.rawValue ?? "nil")")
		guard let current = stack.last else {
			logger.error("replaceCurrentView(): Stack is empty, but shouldn't at this point. Aborting.")
			return
		}
		if current.loadingState == view.loadingState,
		   current.tracks?.count == view.tracks?.count,
		   current.albums?.count == view.albums?.count,
		   current.playlistItems?.count == view.playlistItems?.count,
		   view == current {
			logger.debug("replaceCurrentView(): Fetched View \(view.viewType.rawValue) is exactly the same, so it's not replaced")
			return
		}
		if current.id == view.id {
			stack[stack.count - 1] = view
			if !history.isEmpty {
				if let historyId = history.last?.id, historyId == view.id {
					history[history.count - 1] = view
				} else {
					addToHistory(view)
				}
			}
		} else {
			logger.debug("replaceCurrentView(): Fetched View \(view.viewType.rawValue) is completely different View, so it's not replaced")
		}
	}
	
	private func doNothing() {
		logger.debug("ViewState doNothing(): \(self.stack.last?.viewType.rawValue ?? "nil")")
		refreshTask?.cancel()
		refreshTask = nil
	}
}
