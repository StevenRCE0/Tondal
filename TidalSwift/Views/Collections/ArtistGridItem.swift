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
	@Environment(\.columnIndex) private var columnIndex
	@AppStorage("GridItemSize") private var gridItemSize: Double = 170
	/// Set inside a grid, which grows its items to fill the width
	@Environment(\.gridItemSize) private var gridFillSize
	
	private var itemSize: CGFloat {
		gridFillSize ?? CGFloat(gridItemSize)
	}
	
	private var isInHierarchy: Bool {
		viewState.stack.contains { $0.viewType == .artist && $0.artist == artist }
	}
	
	var body: some View {
		VStack {
			if let pictureUrl = artist.pictureUrl(session: session, resolution: 320) {
				AsyncImage(url: pictureUrl, maxPixelSize: 320)
				.aspectRatio(contentMode: .fill)
				.frame(width: itemSize, height: itemSize)
				.cornerRadius(CORNERRADIUS)
				.shadow(radius: SHADOWRADIUS, y: SHADOWY)
				.accessibilityHidden(true)
			} else {
				ZStack {
					Rectangle()
						.fill(.black)
						.frame(width: itemSize, height: itemSize)
						.cornerRadius(CORNERRADIUS)
						.shadow(radius: SHADOWRADIUS, y: SHADOWY)
					Text(artist.name)
						.foregroundStyle(.white)
						.multilineTextAlignment(.center)
						.lineLimit(5)
						.frame(width: itemSize)
				}
			}
			Text(artist.name)
				.lineLimit(1)
				.frame(width: itemSize)
		}
		.padding(6)
		.background(
			RoundedRectangle(cornerRadius: 6, style: .continuous)
				.fill(isInHierarchy ? Color.accentColor.opacity(0.12) : Color.clear)
		)
		.overlay(
			RoundedRectangle(cornerRadius: 6, style: .continuous)
				.strokeBorder(isInHierarchy ? Color.accentColor.opacity(0.45) : Color.clear, lineWidth: 1.5)
		)
		.help(artist.name)
		.onTapGesture(count: 2, perform: play)
		.onTapGesture(count: 1, perform: open)
		.accessibilityElement(children: .combine)
		.accessibilityAddTraits(.isButton)
		.accessibilityAction(.default, open)
		.accessibilityAction(named: "Play", play)
		.contextMenu {
			ArtistContextMenu(artist: artist, session: session, player: player)
		}
	}
	
	private func open() {
		logger.debug("First Click. \(artist.name)")
		viewState.navigate(to: [.artist(id: artist.id, artist: artist)], from: columnIndex)
	}
	
	private func play() {
		logger.debug("\(artist.name)")
		player.add(artist: artist, .now)
		viewState.navigate(to: [.artist(id: artist.id, artist: artist)], openFirstTrackAsNowPlaying: true, from: columnIndex)
	}
}
