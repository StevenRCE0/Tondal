//
//  VideoGridItem.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 01.08.20.
//  Copyright © 2020 Melvin Gundlach. All rights reserved.
//

import SwiftUI
import TidalSwiftLib

struct VideoGridItem: View {
	let video: Video
	let showArtist: Bool
	let session: Session
	let player: Player
	
	@Environment(Offline.self) private var offline
	@GridItemWidth private var itemSize
	
	private var isOffline: Bool {
		offline.isVideoOffline(video: video)
	}
	
	var body: some View {
		VStack {
			GridArtwork(url: video.imageUrl(session: session, resolution: 320), title: video.title, size: itemSize, contentMode: .fit)
			titleTextWithBadges(
				video.title,
				badges: Badges(for: video, isOffline: isOffline)
			)
			.lineLimit(1)
			.frame(width: itemSize)
			if showArtist {
				HeaderArtistsLink(artists: video.artists, placement: .gridItem)
					.fontWeight(.light)
					.frame(width: itemSize)
			}
		}
		.padding(Tile.padding)
		.help("\(video.title) – \(video.artists.formArtistString())")
		.accessibilityElement(children: .combine)
		#if canImport(AppKit)
		.onTapGesture(count: 2, perform: play)
		.accessibilityAddTraits(.isButton)
		.accessibilityAction(.default, play)
		#endif
		.contextMenu {
			VideoContextMenu(video: video, session: session, player: player)
		}
	}
	
	#if canImport(AppKit)
	private func play() {
		Task {
			await player.play(video: video)
		}
	}
	#endif
}
