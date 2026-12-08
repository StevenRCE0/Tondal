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
	@Environment(\.columnIndex) private var columnIndex
	@AppStorage("GridItemSize") private var gridItemSize: Double = 170
	/// Set inside a grid, which grows its items to fill the width
	@Environment(\.gridItemSize) private var gridFillSize
	
	private var itemSize: CGFloat {
		gridFillSize ?? CGFloat(gridItemSize)
	}
	
	private var isInHierarchy: Bool {
		viewState.stack.contains { $0.viewType == .mix && $0.mix == mix }
	}
	
	var body: some View {
		VStack {
			MixImage(mix: mix, highResolutionImages: false)
				.frame(width: itemSize, height: itemSize)
				.cornerRadius(CORNERRADIUS)
				.shadow(radius: SHADOWRADIUS, y: SHADOWY)
				.accessibilityHidden(true)
			
			Text(mix.title)
				.frame(width: itemSize)
			Text(mix.subTitle)
				.fontWeight(.light)
				.foregroundStyle(Color.secondary)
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
		.onTapGesture(count: 2, perform: play)
		.onTapGesture(count: 1, perform: open)
		.accessibilityElement(children: .combine)
		.accessibilityAddTraits(.isButton)
		.accessibilityAction(.default, open)
		.accessibilityAction(named: "Play", play)
		.contextMenu {
			MixContextMenu(mix: mix, session: session, player: player)
		}
	}
	
	private func open() {
		logger.debug("First Click. \(mix.title)")
		viewState.navigate(to: [.mix(mix)], from: columnIndex)
	}
	
	private func play() {
		logger.debug("Second Click. \(mix.title)")
		viewState.navigate(to: [.mix(mix)], openFirstTrackAsNowPlaying: true, from: columnIndex)
		Task {
			if let tracks = await session.mixPlaylistTracks(mixId: mix.id) {
				player.add(tracks: tracks, .now)
			}
		}
	}
}

struct MixImage: View {
	let mix: MixesItem
	let highResolutionImages: Bool
	
	private let lowResolution: Int = 160
	private let highResolution: Int = 480
	
	var body: some View {
		if let imageUrl = mix.imageUrl(resolution: highResolutionImages ? highResolution : lowResolution) {
			AsyncImage(url: imageUrl, maxPixelSize: highResolutionImages ? highResolution : lowResolution)
		} else {
			Rectangle()
		}
	}
}
