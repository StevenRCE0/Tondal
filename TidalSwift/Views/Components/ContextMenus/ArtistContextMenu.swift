import SwiftUI

struct ArtistContextMenu: View {
	let artist: MediaArtist
	let player: Player
	
	@Environment(ViewState.self) private var viewState
	@Environment(Offline.self) private var offline: Offline?
	@Environment(LibraryState.self) private var library
	@Environment(AccountBrowser.self) private var browser
	@Environment(\.collectionSelection) private var selection
	
	var body: some View {
		if let batch = selection?.batch(of: MediaArtist.self, including: artist.collectionKey) {
			ArtistBatchMenu(artists: batch, player: player)
		} else {
			itemMenu
		}
	}
	
	@ViewBuilder
	private var itemMenu: some View {
		QueueButtons { player.add(artist: artist, $0) }
		Divider()
		if library.isEditable, !library.contains(artist.id) {
			Button("Add to Library") {
				library.add(artist: artist)
			}
			Divider()
		}
		if let offline {
			Button("Download all Albums") {
				Task {
					guard let albums = try? await browser.service.artistAlbums(artist.id, filter: .albums) else { return }
					for album in albums where !offline.isOffline(album: album.id) {
						await offline.add(album: album.id)
					}
				}
			}
			Divider()
		}
		if browser.supports(.radio) {
			RadioButton(player: player) { try? await browser.service.radio(for: artist.id) }
		}
		ShowImageButton("Picture", url: browser.artworkURL(artist.artwork, size: 750), windowTitle: artist.name)
		#if canImport(AppKit)
		if browser.supports(.artistBios) {
			Button("Bio") {
				let controller = ResizableWindowControllerFactory.create(rootView:
					ArtistBioView(service: browser.service, artist: artist)
						.environment(viewState)
				)
				controller.window?.title = "Bio – \(artist.name)"
				controller.showWindow(nil)
			}
		}
		#endif
		CopyURLButton(url: artist.webURL)
		if library.isEditable, library.contains(artist.id) {
			Divider()
			RemovalButton.library(artist.name) {
				library.remove(artist: artist)
			}
		}
	}
}

struct ArtistBatchMenu: View {
	let artists: [MediaArtist]
	let player: Player
	
	@Environment(LibraryState.self) private var library
	
	var body: some View {
		Section("\(artists.count) Artists") {
			QueueButtons { player.add(artists: artists, $0) }
		}
		Divider()
		if library.isEditable {
			LibraryButtons(
				adding: artists.filter { !library.contains($0.id) },
				add: library.add(artist:)
			)
			RemovalButtons(
				kind: "Artists",
				removeFromLibrary: artists.filter { library.contains($0.id) }
					.action(library.remove(artist:))
			)
		}
	}
}
