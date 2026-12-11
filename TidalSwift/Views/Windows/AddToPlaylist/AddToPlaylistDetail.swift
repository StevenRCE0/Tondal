//
//  AddToPlaylistDetail.swift
//  TidalSwift
//

import SwiftUI
import TidalSwiftLib
import OSLog

private let logger = Logger(category: "AddToPlaylistDetail")

struct AddToPlaylistDetail: View {
	let playlist: Playlist
	let items: [PlaylistItem]
	let session: Session
	let player: Player
	let onAdded: () -> Void

	@Environment(Offline.self) private var offline
	@Environment(ViewState.self) private var viewState

	@State private var playlistItems: [PlaylistItem]?
	@State private var loadingState: LoadingState = .loading
	@State private var isAdding = false
	@State private var failed = false

	private var newItems: [PlaylistItem] {
		guard let playlistItems else { return items }
		let existing = Set(playlistItems.map(\.mediaId))
		var seen = Set<Int>()
		return items.filter { !existing.contains($0.mediaId) && seen.insert($0.mediaId).inserted }
	}

	var body: some View {
		VStack(spacing: 0) {
			ColumnHeaderBar(title: playlist.title) {
				ColumnSubtitleText(text: subtitle)
			} trailingContent: {
				if isAdding {
					ProgressView()
						.controlSize(.small)
				}
				Button {
					add()
				} label: {
					Text(newItems.isEmpty ? "Already Added" : "Add \(newItems.countDescription)")
						.lineLimit(1)
				}
				.buttonStyle(.borderedProminent)
				.controlSize(.regular)
				.keyboardShortcut(.defaultAction)
				.disabled(newItems.isEmpty || isAdding || playlistItems == nil)
			}

			if let playlistItems {
				BookletLayout {
					if playlistItems.isEmpty {
						Text("No Tracks Yet")
							.font(.system(size: 13))
							.foregroundStyle(.secondary)
							.frame(maxWidth: .infinity, maxHeight: .infinity)
					} else {
						ScrollView {
							TrackList(
								items: playlistItems,
								showCover: true,
								showAlbumTrackNumber: false,
								showArtist: true,
								showAlbum: false,
								playlist: nil,
								session: session,
								player: player,
								opensTracks: false
							)
							.frame(maxWidth: .infinity, alignment: .leading)
							.columnContentPadding(horizontal: false)
						}
					}
				} info: { width in
					PlaylistInfoColumn(playlist: playlist, items: playlistItems, width: width, session: session)
				}
			} else if loadingState == .loading {
				ProgressView()
					.frame(maxWidth: .infinity, maxHeight: .infinity)
			} else {
				Text("Couldn't load the playlist")
					.font(.system(size: 13))
					.foregroundStyle(.secondary)
					.frame(maxWidth: .infinity, maxHeight: .infinity)
			}
		}
		.loadingTask {
			loadingState = .loading
			playlistItems = await session.playlistItems(playlistId: playlist.uuid)
			loadingState = playlistItems == nil ? .error : .successful
		}
	}

	private var subtitle: String {
		if failed {
			return "Tidal didn't accept the change. Try again later."
		}
		let duplicateCount = items.count - newItems.count
		guard playlistItems != nil, duplicateCount > 0 else {
			return "\(items.countDescription) to add"
		}
		return newItems.isEmpty
			? "Everything is in this playlist already"
			: "\(duplicateCount) already in this playlist, which won't be added again"
	}

	private func add() {
		let ids = newItems.map(\.mediaId)
		guard !ids.isEmpty else { return }
		isAdding = true
		failed = false
		Task {
			logger.debug("Add \(ids.count) items to \(playlist.title)")
			let success = await viewState.loading { await session.playlistEditing.addTracks(ids, to: playlist.uuid, duplicate: false) }
			isAdding = false
			guard success else {
				logger.error("Tidal didn't add to \(playlist.title)")
				failed = true
				return
			}
			let updated = await session.playlist(playlistId: playlist.uuid)
			offline.syncPlaylist(updated ?? playlist)
			viewState.playlistChanged(uuid: playlist.uuid, playlist: updated)
			onAdded()
		}
	}
}
