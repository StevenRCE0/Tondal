//
//  MixPanel.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 01.08.20.
//  Copyright © 2020 Melvin Gundlach. All rights reserved.
//

import SwiftUI

struct MixPanel: View {
	let player: Player
	
	@Environment(ViewState.self) private var viewState
	@Environment(\.columnID) private var columnID
	
	var body: some View {
		VStack(spacing: 0) {
			ColumnHeaderBar(
				title: viewState.view(id: columnID)?.mix?.title ?? "Mix",
				subtitle: viewState.view(id: columnID)?.mix?.subtitle
			)
			
			if viewState.view(id: columnID)?.tracks == nil, viewState.view(id: columnID)?.loadingState == .error {
				PanelUnavailable(
					title: "Mix Unavailable",
					offlineMessage: "Mixes can't be downloaded. Connect to the internet to load this one."
				)
			} else {
				ScrollView {
					VStack(alignment: .leading) {
						if let mix = viewState.view(id: columnID)?.mix, let tracks = viewState.view(id: columnID)?.tracks {
							HStack {
								let image = MixImage(mix: mix, highResolutionImages: false)
									.frame(width: 100, height: 100)
									.cornerRadius(Artwork.cornerRadius)
								#if canImport(AppKit)
								Button {
									let controller = ResizableWindowControllerFactory.create(rootView: MixImage(mix: mix, highResolutionImages: true), width: 640, height: 640)
									controller.window?.title = mix.title
									controller.showWindow(nil)
								} label: {
									image
										.accessibilityLabel("Show image in new window")
										.help("Show image in new window")
								}
								.buttonStyle(.plain)
								#else
								image
								#endif
							
								VStack(alignment: .leading) {
									Text(mix.title)
										.font(.serifHeading(size: 22, weight: .semibold))
										.lineLimit(2)
									Text(mix.subtitle ?? "")
										.foregroundStyle(.secondary)
								}
								Spacer(minLength: 0)
							}
							.frame(height: 100)
							.padding(.bottom, Panel.groupSpacing)
						
							TrackList(tracks: tracks, showCover: true, showAlbumTrackNumber: false,
									  showArtist: true, showAlbum: true, playlist: nil,
									  player: player)
						}
						Spacer(minLength: 0)
					}
					.columnContentPadding()
				}
			}
		}
		.reloadsWhenOnline()
	}
}

