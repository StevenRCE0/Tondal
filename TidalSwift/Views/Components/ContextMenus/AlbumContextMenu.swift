import SwiftUI

struct AlbumContextMenu: View {
	let album: MediaAlbum
	let player: Player
	
	@Environment(ViewState.self) private var viewState
	@Environment(PlaylistEditingValues.self) private var playlistEditingValues
	@Environment(Offline.self) private var offline: Offline?
	@Environment(LibraryState.self) private var library
	@Environment(AccountBrowser.self) private var browser
	@Environment(\.collectionSelection) private var selection
	
	private var isOffline: Bool {
		offline?.isOffline(album: album.id) ?? false
	}
	
	var body: some View {
		if let batch = selection?.batch(of: MediaAlbum.self, including: album.collectionKey) {
			AlbumBatchMenu(albums: batch, player: player)
		} else {
			itemMenu
		}
	}
	
	@ViewBuilder
	private var itemMenu: some View {
		let isAvailable = album.isPlayable
		if isAvailable {
			QueueButtons { player.add(album: album, $0) }
		} else {
			Text("Album not available")
				.italic()
		}
		Divider()
		GoToArtistButtons(artists: album.artists)
		if library.isEditable, !library.contains(album.id) {
			Button("Add to Library") {
				library.add(album: album)
			}
		}
		if isAvailable {
			if browser.canEditPlaylists {
				Button("Add to Playlist…") {
					Task {
						if let tracks = try? await browser.service.albumTracks(album.id) {
							playlistEditingValues.addToPlaylist(tracks: tracks)
						}
					}
				}
			}
			if let offline, !isOffline {
				Divider()
				Button("Download") {
					Task { await offline.add(album: album.id) }
				}
			}
			Divider()
			ShowImageButton("Cover", url: browser.artworkURL(album.artwork, size: 1280), windowTitle: album.title)
			CopyURLButton(url: album.webURL)
		}
		let removesDownload = isAvailable && isOffline
		let removesFromLibrary = library.isEditable && library.contains(album.id)
		if removesDownload || removesFromLibrary {
			Divider()
			if removesDownload, let offline {
				RemovalButton.download(of: album.title) {
					Task {
						await offline.remove(album: album.id)
						viewState.refreshCurrentView()
					}
				}
			}
			if removesFromLibrary {
				RemovalButton.library(album.title) {
					library.remove(album: album)
				}
			}
		}
	}
}

struct AlbumBatchMenu: View {
	let albums: [MediaAlbum]
	let player: Player
	
	@Environment(ViewState.self) private var viewState
	@Environment(PlaylistEditingValues.self) private var playlistEditingValues
	@Environment(Offline.self) private var offline: Offline?
	@Environment(LibraryState.self) private var library
	@Environment(AccountBrowser.self) private var browser
	
	var body: some View {
		let available = albums.filter(\.isPlayable)
		Section("\(albums.count) Albums") {
			if available.isEmpty {
				Text("Albums not available")
					.italic()
			} else {
				QueueButtons { player.add(albums: available, $0) }
			}
		}
		Divider()
		if library.isEditable {
			LibraryButtons(
				adding: albums.filter { !library.contains($0.id) },
				add: { library.add(album: $0) }
			)
		}
		if !available.isEmpty {
			if browser.canEditPlaylists {
				Button("Add to Playlist…") {
					Task {
						var tracks: [MediaTrack] = []
						for album in available {
							tracks += (try? await browser.service.albumTracks(album.id)) ?? []
						}
						guard !tracks.isEmpty else { return }
						playlistEditingValues.addToPlaylist(tracks: tracks)
					}
				}
			}
			if let offline {
				DownloadButtons(
					adding: available.filter { !offline.isOffline(album: $0.id) },
					add: { await offline.add(album: $0.id) }
				)
			}
		}
		RemovalButtons(
			kind: "Albums",
			removeDownloads: offline.flatMap { offline in
				available.filter { offline.isOffline(album: $0.id) }
					.action({ await offline.remove(album: $0.id) }, then: viewState.refreshCurrentView)
			},
			removeFromLibrary: library.isEditable ? albums.filter { library.contains($0.id) }.action { library.remove(album: $0) } : nil
		)
	}
}
