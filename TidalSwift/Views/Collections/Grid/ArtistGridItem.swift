//
//  ArtistGridItem.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 01.08.20.
//  Copyright © 2020 Melvin Gundlach. All rights reserved.
//

import SwiftUI
import TidalSwiftLib
import OSLog

private let logger = Logger(category: "ArtistGridItem")

struct ArtistGridItem: View {
	let artist: Artist
	let session: Session
	let player: Player
	
	@Environment(ViewState.self) private var viewState
	@Environment(\.columnID) private var columnID
	@GridItemWidth private var itemSize
	
	private var isInHierarchy: Bool {
		viewState.stack.contains { $0.viewType == .artist && $0.artist == artist }
	}

	var body: some View {
		VStack {
			GridArtwork(url: artist.pictureUrl(session: session, resolution: 320), title: artist.name, size: itemSize, placeholderLineLimit: 5)
			Text(artist.name)
				.lineLimit(1)
				.frame(width: itemSize)
		}
		.selectableGridItem(key: artist.collectionKey, isOpen: isInHierarchy, open: open, play: play)
		.help(artist.name)
		.contextMenu {
			ArtistContextMenu(artist: artist, session: session, player: player)
		}
	}

	private func open(scrollsToTarget: Bool) {
		logger.debug("First Click. \(artist.name)")
		viewState.navigate(to: [.artist(id: artist.id, artist: artist)], from: columnID, scrollsToTarget: scrollsToTarget)
	}
	
	private func play() {
		logger.debug("\(artist.name)")
		player.add(artist: artist, .now)
		viewState.navigate(to: [.artist(id: artist.id, artist: artist)], openFirstTrackAsNowPlaying: true, from: columnID)
	}
}
