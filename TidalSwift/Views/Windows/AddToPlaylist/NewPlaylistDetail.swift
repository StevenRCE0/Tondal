//
//  NewPlaylistDetail.swift
//  TidalSwift
//

import SwiftUI
import TidalSwiftLib
import OSLog

private let logger = Logger(category: "NewPlaylistDetail")

struct NewPlaylistDetail: View {
	let items: [PlaylistItem]
	let session: Session
	let onCreated: (Playlist) -> Void

	@Environment(LibraryState.self) private var library
	@Environment(ViewState.self) private var viewState
	@Environment(Offline.self) private var offline

	@State private var title = ""
	@State private var description = ""
	@State private var isCreating = false
	@State private var failure: String?
	@FocusState private var isTitleFocused: Bool

	private var trimmedTitle: String {
		title.trimmingCharacters(in: .whitespacesAndNewlines)
	}

	var body: some View {
		VStack(spacing: 0) {
			ColumnHeaderBar(title: trimmedTitle.isEmpty ? "New Playlist" : trimmedTitle) {
				ColumnSubtitleText(text: failure ?? "\(items.countDescription) to add")
			} trailingContent: {
				if isCreating {
					ProgressView()
						.controlSize(.small)
				}
				Button("Create Playlist") {
					create()
				}
				.buttonStyle(.borderedProminent)
				.keyboardShortcut(.defaultAction)
				.disabled(trimmedTitle.isEmpty || isCreating)
			}

			Form {
				TextField("Title", text: $title)
					.focused($isTitleFocused)
				TextField("Description", text: $description, prompt: Text("Optional"), axis: .vertical)
					.lineLimit(3...6)
			}
			.formStyle(.grouped)
			.frame(maxWidth: 520)
			.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
			.disabled(isCreating)
		}
		.onAppear {
			isTitleFocused = true
		}
	}

	private func create() {
		guard !trimmedTitle.isEmpty else { return }
		isCreating = true
		failure = nil
		Task {
			defer { isCreating = false }
			guard let playlist = await viewState.loading({ await session.playlistEditing.create(title: trimmedTitle, description: description) }) else {
				logger.error("Error creating Playlist")
				failure = "Couldn't create the playlist. Try again later."
				return
			}
			library.playlistCreated(playlist)
			let ids = items.map(\.mediaId)
			let added = ids.isEmpty
				? true
				: await session.playlistEditing.addTracks(ids, to: playlist.uuid, duplicate: false)
			guard added else {
				logger.error("Tidal didn't add to the new playlist \(playlist.title)")
				failure = "The playlist was created, but Tidal didn't add the tracks to it."
				return
			}
			if let updated = await session.playlist(playlistId: playlist.uuid) {
				offline.syncPlaylist(updated)
			}
			onCreated(playlist)
		}
	}
}
