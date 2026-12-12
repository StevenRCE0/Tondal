import SwiftUI

struct TrackContextMenu: View {
	let track: MediaTrack
	let indexInPlaylist: Int?
	let playlist: MediaPlaylist?
	let collectionKey: String?
	let player: Player
	
	@Environment(ViewState.self) private var viewState
	@Environment(PlaylistEditingValues.self) private var playlistEditingValues
	@Environment(LibraryState.self) private var library
	@Environment(AccountBrowser.self) private var browser
	@Environment(\.columnID) private var columnID
	@Environment(\.collectionSelection) private var selection
	
	init(
		track: MediaTrack,
		indexInPlaylist: Int? = nil,
		playlist: MediaPlaylist? = nil,
		collectionKey: String? = nil,
		player: Player
	) {
		self.track = track
		self.collectionKey = collectionKey
		self.player = player
		self.indexInPlaylist = indexInPlaylist
		self.playlist = playlist
	}
	
	var body: some View {
		if let collectionKey, let batch = selection?.batch(of: MediaTrack.self, including: collectionKey) {
			TrackBatchMenu(tracks: batch, player: player)
		} else {
			itemMenu
		}
	}
	
	@ViewBuilder
	private var itemMenu: some View {
		if track.isPlayable {
			QueueButtons { player.add(track: track, $0) }
		} else {
			Text("Track not available")
				.italic()
		}
		Divider()
		GoToArtistButtons(artists: track.artists)
		if let album = track.album {
			Button("Go to Album", systemImage: "square.stack") {
				viewState.navigate(to: [.album(album)], from: columnID)
			}
			.labelStyle(.titleAndIcon)
		}
		Divider()
		if library.isEditable, !library.contains(track.id) {
			Button("Add to Library") {
				library.add(track: track)
			}
		}
		if browser.canEditPlaylists, track.isPlayable {
			Button("Add to Playlist…") {
				playlistEditingValues.addToPlaylist(tracks: [track])
			}
		}
		Divider()
		if track.isPlayable {
			if browser.supports(.radio) {
				RadioButton(player: player) { try? await browser.service.radio(for: track.id) }
			}
			ShowImageButton("Cover", url: browser.artworkURL(track.album?.artwork, size: 1280), windowTitle: "\(track.title) – \(track.album?.title ?? "")")
			CopyURLButton(url: track.webURL)
		}
		let isInLibrary = library.isEditable && library.contains(track.id)
		if indexInPlaylist != nil || isInLibrary {
			Divider()
			if let indexInPlaylist {
				Button(role: .destructive) {
					playlistEditingValues.removeFromPlaylist(.track(track), at: indexInPlaylist, of: playlist)
				} label: {
					DestructiveLabel("Remove from Playlist…", systemImage: "trash")
				}
			}
			if isInLibrary {
				RemovalButton.library(track.title) {
					library.remove(track: track)
				}
			}
		}
	}
}

struct TrackBatchMenu: View {
	let tracks: [MediaTrack]
	let player: Player
	
	@Environment(PlaylistEditingValues.self) private var playlistEditingValues
	@Environment(LibraryState.self) private var library
	@Environment(AccountBrowser.self) private var browser
	
	var body: some View {
		let playable = tracks.filter(\.isPlayable)
		Section("\(tracks.count) Tracks") {
			if playable.isEmpty {
				Text("Tracks not available")
					.italic()
			} else {
				QueueButtons { player.add(tracks: playable, $0) }
			}
		}
		Divider()
		if library.isEditable {
			LibraryButtons(
				adding: tracks.filter { !library.contains($0.id) },
				add: library.add(track:)
			)
		}
		if browser.canEditPlaylists, !playable.isEmpty {
			Button("Add to Playlist…") {
				playlistEditingValues.addToPlaylist(tracks: playable)
			}
		}
		RemovalButtons(
			kind: "Tracks",
			removeFromLibrary: library.isEditable ? tracks.filter { library.contains($0.id) }.action(library.remove(track:)) : nil
		)
	}
}
