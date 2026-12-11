//
//  TrackGridItem.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 01.08.20.
//  Copyright © 2020 Melvin Gundlach. All rights reserved.
//

import SwiftUI
import TidalSwiftLib
import OSLog

private let logger = Logger(category: "TrackGridItem")

struct TrackGridItem: View {
	let track: Track
	let showArtist: Bool
	let session: Session
	let player: Player
	
	@Environment(Offline.self) private var offline
	
	private var isOffline: Bool {
		offline.isTrackOffline(track: track)
	}
	
	var body: some View {
		VStack {
			GridArtwork(url: track.album.getCoverUrl(session: session, resolution: 320), title: track.title, size: 160, contentMode: .fit, placeholderLineLimit: 5)
			titleTextWithBadges(
				track.title,
				subtitle: track.version,
				badges: Badges(for: track, isOffline: isOffline)
			)
			.lineLimit(1)
			.frame(width: 160)
			if showArtist {
				HeaderArtistsLink(artists: track.artists, placement: .gridItem)
					.fontWeight(.light)
					.frame(width: 160)
			}
		}
		.padding(Tile.padding)
		.help(toolTipString)
		.onTapGesture(count: 2, perform: play)
		.accessibilityElement(children: .combine)
		.accessibilityAddTraits(.isButton)
		.accessibilityAction(.default, play)
		.contextMenu {
			TrackContextMenu(track: track, session: session, player: player)
		}
	}
	
	private func play() {
		logger.debug("\(track.title)")
		player.add(track: track, .now)
	}
	
	private var toolTipString: String {
		var s = track.title
		if let version = track.version {
			s += " (\(version))"
		}
		s += track.artists.formArtistString()
		return s
	}
}
