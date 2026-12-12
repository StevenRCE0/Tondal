//
//  VideoContextMenu.swift
//  TidalSwift
//
//  Created by Melvin Gundlach on 01.08.20.
//  Copyright © 2020 Melvin Gundlach. All rights reserved.
//

import SwiftUI

struct VideoContextMenu: View {
	let video: MediaVideo
	var indexInPlaylist: Int? = nil
	var playlist: MediaPlaylist? = nil
	let player: Player
	
	@Environment(ViewState.self) private var viewState
	@Environment(Offline.self) private var offline: Offline?
	@Environment(LibraryState.self) private var library
	@Environment(PlaylistEditingValues.self) private var playlistEditingValues
	@Environment(AccountBrowser.self) private var browser
	
	private var isOffline: Bool {
		offline?.isOffline(video: video.id) ?? false
	}
	
	var body: some View {
		let isAvailable = video.availability.isPlayable
		if isAvailable {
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
		if library.isEditable, !library.contains(video.id) {
			Button("Add to Library") {
				library.add(video: video)
			}
		}
		if isAvailable {
			if browser.canEditPlaylists {
				Button("Add to Playlist…") {
					playlistEditingValues.addToPlaylist(items: [.video(video)])
				}
			}
			if let offline, !isOffline {
				Divider()
				Button("Download") {
					Task { await offline.add(video: video.id) }
				}
			}
			#if canImport(AppKit)
			Divider()
			ShowImageButton("Preview Image", url: browser.artworkURL(video.artwork, size: 1280), windowTitle: video.title)
			#endif
		}
		let removesFromPlaylist = indexInPlaylist != nil && playlist != nil
		let removesDownload = isAvailable && (offline?.isOfflineOnItsOwn(video: video.id) ?? false)
		let removesFromLibrary = library.isEditable && library.contains(video.id)
		if removesFromPlaylist || removesDownload || removesFromLibrary {
			Divider()
			if let indexInPlaylist, let playlist {
				Button(role: .destructive) {
					playlistEditingValues.removeFromPlaylist(.video(video), at: indexInPlaylist, of: playlist)
				} label: {
					DestructiveLabel("Remove from Playlist…", systemImage: "trash")
				}
			}
			if removesDownload, let offline {
				RemovalButton.download(of: video.title) {
					Task {
						await offline.remove(video: video.id)
						viewState.refreshCurrentView()
					}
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
