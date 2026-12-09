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
			if let coverUrl = track.album.getCoverUrl(session: session, resolution: 320) {
				AsyncImage(url: coverUrl, maxPixelSize: 320)
				.aspectRatio(contentMode: .fit)
				.frame(width: 160, height: 160)
				.cornerRadius(CORNERRADIUS)
				.accessibilityHidden(true)
			} else {
				ZStack {
					Rectangle()
						.frame(width: 160, height: 160)
					Text(track.title)
						.foregroundStyle(.white)
						.multilineTextAlignment(.center)
						.lineLimit(5)
						.frame(width: 160)
				}
			}
			titleTextWithBadges(
				track.title,
				subtitle: track.version,
				badges: track.badgeSymbols(isOffline: isOffline)
			)
			.lineLimit(1)
			.frame(width: 160)
			if showArtist {
				Text(track.artists.formArtistString())
					.fontWeight(.light)
					.foregroundStyle(Color.secondary)
					.lineLimit(1)
					.frame(width: 160)
			}
		}
		.padding(5)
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
