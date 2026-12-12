//
//  PlaylistGridItem.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 01.08.20.
//  Copyright © 2020 Melvin Gundlach. All rights reserved.
//

import SwiftUI
import OSLog

private let logger = Logger(category: "PlaylistGridItem")

struct PlaylistGridItem: View {
	let playlist: MediaPlaylist
	let player: Player
	
	@Environment(ViewState.self) private var viewState
	@Environment(Offline.self) private var offline: Offline?
	@Environment(AccountBrowser.self) private var browser
	@Environment(\.columnID) private var columnID
	@GridItemWidth private var itemSize
	
	private var isOffline: Bool {
		offline?.isOffline(playlist: playlist.id) ?? false
	}
	
	private var isInHierarchy: Bool {
		viewState.stack.contains { $0.viewType == .playlist && $0.playlist == playlist }
	}

	var body: some View {
		VStack {
			GridArtwork(url: browser.artworkURL(playlist.artwork, size: 320), title: playlist.title, size: itemSize)
			titleTextWithBadges(
				playlist.title,
				badges: Badges(for: playlist, isOffline: isOffline)
			)
			.lineLimit(1)
			.frame(width: itemSize)
		}
		.selectableGridItem(key: playlist.collectionKey, isOpen: isInHierarchy, open: open, play: play)
		.help(playlist.title)
		.contextMenu {
			PlaylistContextMenu(playlist: playlist, player: player)
		}
	}

	private func open(scrollsToTarget: Bool) {
		logger.debug("First Click. \(playlist.title)")
		viewState.navigate(to: [.playlist(playlist)], from: columnID, scrollsToTarget: scrollsToTarget)
	}
	
	private func play() {
		logger.debug("Second Click. \(playlist.title)")
		player.add(playlist: playlist, .now)
		viewState.navigate(to: [.playlist(playlist)], openFirstTrackAsNowPlaying: true, from: columnID)
	}
}
