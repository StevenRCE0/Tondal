//
//  VideoContextMenu.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 01.08.20.
//  Copyright © 2020 Melvin Gundlach. All rights reserved.
//

import SwiftUI
import TidalSwiftLib

struct VideoContextMenu: View {
	let video: Video
	var indexInPlaylist: Int? = nil
	var playlist: Playlist? = nil
	let session: Session
	let player: Player
	
	@Environment(ViewState.self) private var viewState
	@Environment(Offline.self) private var offline
	@Environment(LibraryState.self) private var library
	@Environment(PlaylistEditingValues.self) private var playlistEditingValues
	
	private var isOffline: Bool {
		offline.isVideoOffline(video: video)
	}
	
	var body: some View {
		if video.streamReady {
			Button("Play") {
				#if canImport(AppKit)
				Task { await player.play(video: video) }
				#endif
			}
		} else {
			Text("Video not available")
				.italic()
		}
		Divider()
		GoToArtistButtons(artists: video.artists)
		if !library.contains(video: video) {
			Button("Add to Library") {
				library.add(video: video)
			}
		}
		if video.streamReady {
			Button("Add to Playlist…") {
				playlistEditingValues.addToPlaylist(items: [.video(video)])
			}
			if !isOffline {
				Divider()
				Button("Download") {
					offline.add(video: video)
				}
			}
			#if canImport(AppKit)
			Divider()
			ShowImageButton("Preview Image", url: video.imageUrl(session: session, resolution: 1280), windowTitle: video.title)
			#endif
		}
		let removesFromPlaylist = indexInPlaylist != nil && playlist != nil
		let removesDownload = video.streamReady && offline.isVideoOfflineOnItsOwn(video: video)
		let removesFromLibrary = library.contains(video: video)
		if removesFromPlaylist || removesDownload || removesFromLibrary {
			Divider()
			if let indexInPlaylist, let playlist {
				Button(role: .destructive) {
					playlistEditingValues.removeFromPlaylist(.video(video), at: indexInPlaylist, of: playlist)
				} label: {
					DestructiveLabel("Remove from Playlist…", systemImage: "trash")
				}
			}
			if removesDownload {
				RemovalButton.download(of: video.title) {
					offline.remove(video: video)
					viewState.refreshCurrentView()
				}
			}
			if removesFromLibrary {
				RemovalButton.library(video.title) {
					library.remove(video: video)
				}
			}
		}
	}
}
