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
	@Environment(\.collectionSelection) private var selection
	@AppStorage("GridItemSize") private var gridItemSize: Double = 170
	/// Set inside a grid, which grows its items to fill the width
	@Environment(\.gridItemSize) private var gridFillSize
	
	private var itemSize: CGFloat {
		gridFillSize ?? CGFloat(gridItemSize)
	}
	
	private var isInHierarchy: Bool {
		viewState.stack.contains { $0.viewType == .mix && $0.mix == mix }
	}
	
	/// Selected in its collection, or outside one open in the next column
	private var isHighlighted: Bool {
		selection.map { $0.contains(mix.collectionKey) } ?? isInHierarchy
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
				.fill(isHighlighted ? Color.accentColor.opacity(0.12) : Color.clear)
		)
		.overlay(
			RoundedRectangle(cornerRadius: 6, style: .continuous)
				.strokeBorder(isHighlighted ? Color.accentColor.opacity(0.45) : Color.clear, lineWidth: 1.5)
		)
		.id(mix.collectionKey)
		.onTapGesture(count: 2, perform: play)
		.onTapGesture(count: 1, perform: click)
		.accessibilityElement(children: .combine)
		.accessibilityAddTraits(.isButton)
		.accessibilityAction(.default) {
			open()
		}
		.accessibilityAction(named: "Play", play)
		.contextMenu {
			MixContextMenu(mix: mix, session: session, player: player)
		}
	}
	
	/// Selects it in its collection and opens it: in place with Shift, which selects a range, or Option,
	/// and not at all with Command, which adds it to the selection or removes it
	private func click() {
		switch selection?.click(mix.collectionKey) ?? .open(scrollsToTarget: true) {
		case .open(let scrollsToTarget):
			open(scrollsToTarget: scrollsToTarget)
		case .select:
			break
		}
	}
	
	/// - Parameter scrollsToTarget: Without, the columns stay where they are
	private func open(scrollsToTarget: Bool = true) {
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
