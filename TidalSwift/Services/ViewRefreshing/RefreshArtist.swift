//
//  RefreshArtist.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 01.08.20.
//  Copyright © 2020 Melvin Gundlach. All rights reserved.
//

import Foundation
import OSLog

private let logger = Logger(category: "RefreshArtist")

extension ViewState {
	func artist() {
		guard var view = stack.last else {
			return
		}
		guard let artist = stack.last?.artist else {
			view.loadingState = .error
			replaceColumn(with: view)
			return
		}
		
		view.tracks = cache.artistTopTracks[artist.id]
		view.albums = cache.artistAlbums[artist.id]
		view.albumsEpsAndSingles = cache.artistAlbumsEpsAndSingles[artist.id]
		view.albumsAppearances = cache.artistAlbumsAppearances[artist.id]
		view.videos = cache.artistVideos[artist.id]
		view.loadingState = .loading
		replaceColumn(with: view)
		
		let columnID = view.id
		startRefresh(of: columnID) { [self] in
			await refreshArtist(columnID: columnID)
		}
	}
	
	func refreshArtist(columnID: String) async {
		// Its own column, as others may have opened after it meanwhile
		guard var view = self.view(id: columnID) else {
			return
		}
		
		guard let artist = view.artist else {
			guard !Task.isCancelled else { return }
			view.loadingState = .error
			replaceColumn(with: view)
			return
		}
		
		if artist.webURL == nil, artist.artwork == nil {
			logger.debug("Artist incomplete. Loading complete Artist: \(artist.name)")
			if let tArtist = try? await service.artist(artist.id) {
				guard !Task.isCancelled else { return }
				view.artist = tArtist
			} else {
				guard !Task.isCancelled else { return }
				view.loadingState = .error
				replaceColumn(with: view)
				return
			}
		}
		
		let service = service
		let hasVideos = service.supports(.videos)
		async let topTracks = try? service.artistTopTracks(artist.id)
		async let albums = try? service.artistAlbums(artist.id, filter: .albums)
		async let epsAndSingles = try? service.artistAlbums(artist.id, filter: .epsAndSingles)
		async let appearances = try? service.artistAlbums(artist.id, filter: .appearances)
		async let videos = hasVideos ? try? service.artistVideos(artist.id) : []
		
		view.tracks = await topTracks
		view.albums = await albums
		view.albumsEpsAndSingles = await epsAndSingles
		view.albumsAppearances = await appearances
		view.videos = await videos
		
		guard !Task.isCancelled else { return }
		if view.tracks != nil && view.albums != nil && view.videos != nil {
			view.loadingState = .successful
			cache.artistTopTracks[artist.id] = view.tracks
			cache.artistAlbums[artist.id] = view.albums
			cache.artistAlbumsEpsAndSingles[artist.id] = view.albumsEpsAndSingles
			cache.artistAlbumsAppearances[artist.id] = view.albumsAppearances
			cache.artistVideos[artist.id] = view.videos
		} else {
			view.loadingState = .error
		}
		replaceColumn(with: view)
	}
}
