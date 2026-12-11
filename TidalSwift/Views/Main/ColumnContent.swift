//
//  ColumnContent.swift
//  TidalSwift
//

import SwiftUI
import TidalSwiftLib

struct ColumnContent: View {
	let item: TidalSwiftView
	let session: Session
	let player: Player
	
	@Environment(ViewState.self) private var viewState
	
	var body: some View {
		if item.loadingState == .loading && !hasContent {
			if item.viewType.tier >= 1 {
				Color.clear
			} else {
				VStack(spacing: 0) {
					if item.viewType == .search {
						SearchHeaderBar()
					} else {
						ColumnHeaderBar(title: item.displayTitle)
					}
					Spacer()
				}
			}
		} else {
			content
		}
	}
	
	@ViewBuilder
	private var content: some View {
		switch item.viewType {
		case .search:
			SearchView(session: session, player: player)
		case .newReleases:
			NewReleases(session: session, player: player)
		case .myMixes:
			MyMixes(session: session, player: player)
		case .libraryPlaylists, .playlistFolder:
			LibraryPlaylists(session: session, player: player)
		case .libraryAlbums:
			LibraryAlbums(session: session, player: player)
		case .libraryTracks:
			LibraryTracks(session: session, player: player)
		case .libraryVideos:
			LibraryVideos(session: session, player: player)
		case .libraryArtists:
			LibraryArtists(session: session, player: player)
		case .artist:
			ArtistPanel(session: session, player: player, viewState: viewState)
		case .album:
			AlbumPanel(session: session, player: player)
		case .playlist:
			PlaylistPanel(session: session, player: player)
		case .mix:
			MixPanel(session: session, player: player)
		case .track:
			TrackPanel(session: session, player: player)
		}
	}
	
	private var hasContent: Bool {
		item.albums != nil || item.playlists != nil || item.tracks != nil
			|| item.videos != nil || item.artists != nil || item.mixes != nil
			|| item.folderItems != nil || item.playlistItems != nil
			|| item.searchResponse != nil || item.track != nil
	}
}
