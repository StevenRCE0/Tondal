import SwiftUI

struct ColumnContent: View {
	let item: TidalSwiftView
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
			SearchView(player: player)
		case .newReleases:
			NewReleases(player: player)
		case .myMixes:
			MyMixes(player: player)
		case .libraryPlaylists, .playlistFolder:
			LibraryPlaylists(player: player)
		case .libraryAlbums:
			LibraryAlbums(player: player)
		case .libraryTracks:
			LibraryTracks(player: player)
		case .libraryVideos:
			LibraryVideos(player: player)
		case .libraryArtists:
			LibraryArtists(player: player)
		case .artist:
			ArtistPanel(player: player, viewState: viewState)
		case .album:
			AlbumPanel(player: player)
		case .playlist:
			PlaylistPanel(player: player)
		case .mix:
			MixPanel(player: player)
		case .track:
			TrackPanel(player: player)
		}
	}
	
	private var hasContent: Bool {
		item.albums != nil || item.playlists != nil || item.tracks != nil
			|| item.videos != nil || item.artists != nil || item.mixes != nil
			|| item.folderItems != nil || item.playlistItems != nil
			|| item.searchResponse != nil || item.track != nil
	}
}
