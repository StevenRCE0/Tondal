//
//  PlaylistDraft.swift
//  TidalSwift
//

import OSLog
import TidalSwiftLib

private let logger = Logger(category: "PlaylistDraft")

struct PlaylistDraft: Equatable {
	var title: String
	var description: String
	var isPublic: Bool
	var items: [PlaylistItem]

	init(playlist: Playlist, items: [PlaylistItem]) {
		title = playlist.title
		description = playlist.description ?? ""
		isPublic = playlist.publicPlaylist
		self.items = items
	}

	var trimmedTitle: String {
		title.trimmingCharacters(in: .whitespacesAndNewlines)
	}

	func renames(_ playlist: Playlist) -> Bool {
		trimmedTitle != playlist.title
	}

	func changesVisibility(of playlist: Playlist) -> Bool {
		isPublic != playlist.publicPlaylist
	}

	func apply(to playlist: Playlist, originalItems: [PlaylistItem], with editing: PlaylistEditing) async -> Bool {
		let uuid = playlist.uuid
		var succeeded = true

		if renames(playlist) || description != (playlist.description ?? "") {
			logger.debug("Edit details of \(playlist.title)")
			succeeded = await editing.edit(playlistId: uuid, title: trimmedTitle, description: description) && succeeded
		}
		if changesVisibility(of: playlist) {
			succeeded = await editing.setPublic(isPublic, playlistId: uuid) && succeeded
		}

		let keptIds = Set(items.map(\.id))
		let removed = originalItems.filter { !keptIds.contains($0.id) }
		if !removed.isEmpty {
			logger.debug("Remove \(removed.count) items from \(playlist.title)")
			succeeded = await editing.remove(removed, from: uuid) && succeeded
		}

		let remaining = originalItems.filter { keptIds.contains($0.id) }
		let inOrder = zip(remaining, items).prefix { $0.id == $1.id }.count
		if inOrder < items.count {
			logger.debug("Move \(items.count - inOrder) items in \(playlist.title)")
			succeeded = await editing.move(Array(items[inOrder...]), before: nil, in: uuid) && succeeded
		}
		return succeeded
	}
}
