//
//  AlbumPanel.swift
//  SwiftUI Player
//
//  Created by Melvin Gundlach on 02.08.19.
//  Copyright © 2019 Melvin Gundlach. All rights reserved.
//

import SwiftUI
import TidalSwiftLib

struct AlbumPanel: View {
	let session: Session
	let player: Player

	@Environment(ViewState.self) private var viewState
	@Environment(Offline.self) private var offline
	@Environment(LibraryState.self) private var library
	@Environment(\.columnID) private var columnID

	@State private var isDownloading = false
	@State private var isOffline = false
	@AppStorage("ClassicalInfo") private var showsClassicalInfo = true

	var body: some View {
		VStack(spacing: 0) {
			let currentView = viewState.view(id: columnID)
			if let album = currentView?.album {
				header(for: album, tracks: currentView?.tracks)
			} else {
				ColumnHeaderBar(title: "Album")
			}

			if let album = currentView?.album, let tracks = currentView?.tracks, !tracks.isEmpty {
				BookletLayout {
					ScrollView {
						TrackList(
							tracks: tracks,
							showCover: false,
							showAlbumTrackNumber: true,
							showArtist: false,
							showAlbum: false,
							playlist: nil,
							session: session,
							player: player,
							groupsWorks: showsClassicalInfo
						)
						.frame(maxWidth: .infinity, alignment: .leading)
						.columnContentPadding(horizontal: false)
					}
				} info: { width in
					AlbumInfoColumn(album: album, tracks: tracks, width: width, session: session)
				}
			} else if currentView?.loadingState != .loading {
				PanelUnavailable(title: "Album Unavailable")
			}
		}
		.task(id: viewState.view(id: columnID)?.album?.id) {
			guard let album = viewState.view(id: columnID)?.album else { return }
			isOffline = offline.isAlbumOffline(album: album)
		}
	}

	private func header(for album: Album, tracks: [Track]?) -> some View {
		ColumnHeaderBar(title: album.title) {
			let artists = album.artists ?? (album.artist.map { [$0] } ?? [])
			if !artists.isEmpty {
				HStack(spacing: Inline.spacing) {
					Text("By")
						.foregroundStyle(.secondary)
					HeaderArtistsLink(artists: artists)
				}
				.font(.system(size: 12))
				.lineLimit(1)
			}
		} trailingContent: {
			if let tracks, !tracks.isEmpty {
				HeaderActions {
					HeaderPlayButton(tracks: tracks, player: player, viewState: viewState)
				} more: {
					HeaderLibraryButton(isInLibrary: library.contains(album: album)) {
						if library.contains(album: album) {
							library.remove(album: album)
						} else {
							library.add(album: album)
						}
					}
					HeaderDownloadButton(isOffline: isOffline, isDownloading: isDownloading) {
						toggleDownload(album)
					}
					HeaderShareButton(url: album.url, title: album.title)
				}
			}
		}
	}

	private func toggleDownload(_ album: Album) {
		Task {
			if isOffline {
				await offline.remove(album: album)
				isDownloading = false
				isOffline = false
			} else {
				isDownloading = true
				await offline.add(album: album)
				isOffline = true
			}
			viewState.refreshCurrentView()
		}
	}
}
