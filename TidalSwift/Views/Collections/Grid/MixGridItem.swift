//
//  MixGridItem.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 01.08.20.
//  Copyright © 2020 Melvin Gundlach. All rights reserved.
//

import SwiftUI
import TidalSwiftLib
import OSLog

private let logger = Logger(category: "MixGridItem")

struct MixGridItem: View {
	let mix: MixesItem
	let session: Session
	let player: Player
	
	@Environment(ViewState.self) private var viewState
	@Environment(\.columnID) private var columnID
	@GridItemWidth private var itemSize
	
	private var isInHierarchy: Bool {
		viewState.stack.contains { $0.viewType == .mix && $0.mix == mix }
	}

	var body: some View {
		VStack {
			MixImage(mix: mix, highResolutionImages: false)
				.frame(width: itemSize, height: itemSize)
				.cornerRadius(Artwork.cornerRadius)
				.accessibilityHidden(true)
			
			Text(mix.title)
				.frame(width: itemSize)
			Text(mix.subTitle)
				.fontWeight(.light)
				.foregroundStyle(Color.secondary)
				.lineLimit(1)
				.frame(width: itemSize)
		}
		.selectableGridItem(key: mix.collectionKey, isOpen: isInHierarchy, open: open, play: play)
		.contextMenu {
			MixContextMenu(mix: mix, session: session, player: player)
		}
	}

	private func open(scrollsToTarget: Bool) {
		logger.debug("First Click. \(mix.title)")
		viewState.navigate(to: [.mix(mix)], from: columnID, scrollsToTarget: scrollsToTarget)
	}
	
	private func play() {
		logger.debug("Second Click. \(mix.title)")
		viewState.navigate(to: [.mix(mix)], openFirstTrackAsNowPlaying: true, from: columnID)
		Task {
			if let tracks = await session.mixPlaylistTracks(mixId: mix.id) {
				player.add(tracks: tracks, .now)
			}
		}
	}
}
