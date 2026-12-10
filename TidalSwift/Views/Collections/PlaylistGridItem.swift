//
//  PlaylistGridItem.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 01.08.20.
//  Copyright © 2020 Melvin Gundlach. All rights reserved.
//

import SwiftUI
import TidalSwiftLib
import OSLog

private let logger = Logger(category: "PlaylistGridItem")

struct PlaylistGridItem: View {
	let playlist: Playlist
	let session: Session
	let player: Player
	
	@Environment(ViewState.self) private var viewState
	@Environment(Offline.self) private var offline
	@Environment(\.columnID) private var columnID
	@Environment(\.collectionSelection) private var selection
	@AppStorage("GridItemSize") private var gridItemSize: Double = 170
	/// Set inside a grid, which grows its items to fill the width
	@Environment(\.gridItemSize) private var gridFillSize
	
	private var itemSize: CGFloat {
		gridFillSize ?? CGFloat(gridItemSize)
	}
	
	private var isOffline: Bool {
		offline.isPlaylistOffline(playlist: playlist)
	}
	
	private var isInHierarchy: Bool {
		viewState.stack.contains { $0.viewType == .playlist && $0.playlist == playlist }
	}
	
	/// Selected in its collection, or outside one open in the next column
	private var isHighlighted: Bool {
		selection.map { $0.contains(playlist.collectionKey) } ?? isInHierarchy
	}
	
	var body: some View {
		VStack {
			ZStack(alignment: .bottomTrailing) {
				if let imageUrl = playlist.imageUrl(session: session, resolution: 320) {
					AsyncImage(url: imageUrl, maxPixelSize: 320)
					.aspectRatio(contentMode: .fill)
					.frame(width: itemSize, height: itemSize)
					.contentShape(Rectangle())
					.clipped()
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
						Text(playlist.title)
							.foregroundStyle(.white)
							.multilineTextAlignment(.center)
							.lineLimit(2)
							.frame(width: itemSize)
					}
				}
			}
			titleTextWithBadges(
				playlist.title,
				badges: isOffline ? ["arrow.down.circle.fill"] : []
			)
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
		.help(playlist.title)
		.id(playlist.collectionKey)
		.onTapGesture(count: 2, perform: play)
		.onTapGesture(count: 1, perform: click)
		.accessibilityElement(children: .combine)
		.accessibilityAddTraits(.isButton)
		.accessibilityAction(.default) {
			open()
		}
		.accessibilityAction(named: "Play", play)
		.contextMenu {
			PlaylistContextMenu(playlist: playlist, session: session, player: player)
		}
	}
	
	/// Selects it in its collection and opens it: in place with Shift, which selects a range, or Option,
	/// and not at all with Command, which adds it to the selection or removes it
	private func click() {
		switch selection?.click(playlist.collectionKey) ?? .open(scrollsToTarget: true) {
		case .open(let scrollsToTarget):
			open(scrollsToTarget: scrollsToTarget)
		case .select:
			break
		}
	}
	
	/// - Parameter scrollsToTarget: Without, the columns stay where they are
	private func open(scrollsToTarget: Bool = true) {
		logger.debug("First Click. \(playlist.title)")
		viewState.navigate(to: [.playlist(uuid: playlist.uuid, playlist: playlist)], from: columnID, scrollsToTarget: scrollsToTarget)
	}
	
	private func play() {
		logger.debug("Second Click. \(playlist.title)")
		player.add(playlist: playlist, .now)
		viewState.navigate(to: [.playlist(uuid: playlist.uuid, playlist: playlist)], openFirstTrackAsNowPlaying: true, from: columnID)
	}
}
