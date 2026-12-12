import SwiftUI

struct AlbumPanel: View {
	let player: Player

	@Environment(ViewState.self) private var viewState
	@Environment(Offline.self) private var offline: Offline?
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
							player: player,
							groupsWorks: showsClassicalInfo
						)
						.frame(maxWidth: .infinity, alignment: .leading)
						.columnContentPadding(horizontal: false)
					}
				} info: { width in
					AlbumInfoColumn(album: album, tracks: tracks, width: width)
				}
			} else if currentView?.loadingState != .loading {
				PanelUnavailable(
					title: "Album Unavailable",
					offlineMessage: "This album isn't downloaded. Connect to the internet to load it."
				)
			}
		}
		.reloadsWhenOnline()
		.task(id: viewState.view(id: columnID)?.album?.id) {
			guard let album = viewState.view(id: columnID)?.album else { return }
			isOffline = offline?.isOffline(album: album.id) ?? false
		}
	}

	private func header(for album: MediaAlbum, tracks: [MediaTrack]?) -> some View {
		ColumnHeaderBar(title: album.title) {
			let artists = album.artists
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
					if library.isEditable {
						HeaderLibraryButton(isInLibrary: library.contains(album.id)) {
							if library.contains(album.id) {
								library.remove(album: album)
							} else {
								library.add(album: album)
							}
						}
					}
					if offline != nil {
						HeaderDownloadButton(isOffline: isOffline, isDownloading: isDownloading) {
							toggleDownload(album)
						}
					}
					HeaderShareButton(url: album.webURL, title: album.title)
				}
			}
		}
	}

	private func toggleDownload(_ album: MediaAlbum) {
		guard let offline else { return }
		Task {
			if isOffline {
				await offline.remove(album: album.id)
				isDownloading = false
				isOffline = false
			} else {
				isDownloading = true
				await offline.add(album: album.id)
				isOffline = true
			}
			viewState.refreshCurrentView()
		}
	}
}
