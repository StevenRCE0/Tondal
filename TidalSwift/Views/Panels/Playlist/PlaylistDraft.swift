import OSLog
import TidalSwiftLib

private let logger = Logger(category: "PlaylistDraft")

struct PlaylistDraft: Equatable {
	var title: String
	var description: String
	var isPublic: Bool
	var items: [MediaPlaylistEntry]

	init() {
		title = ""
		description = ""
		isPublic = false
		items = []
	}

	init(playlist: MediaPlaylist, items: [MediaPlaylistEntry]) {
		title = playlist.title
		description = playlist.description ?? ""
		isPublic = playlist.isPublic
		self.items = items
	}

	var trimmedTitle: String {
		title.trimmingCharacters(in: .whitespacesAndNewlines)
	}

	func renames(_ playlist: MediaPlaylist) -> Bool {
		trimmedTitle != playlist.title
	}

	func changesVisibility(of playlist: MediaPlaylist) -> Bool {
		isPublic != playlist.isPublic
	}

	/// - Parameter session: Tidal's, which also sets the visibility. Other providers have none.
	func apply(to playlist: MediaPlaylist, originalItems: [MediaPlaylistEntry], service: any StreamingService, session: Session?) async -> Bool {
		let id = playlist.id
		var succeeded = true

		if renames(playlist) || description != (playlist.description ?? "") {
			logger.debug("Edit details of \(playlist.title)")
			succeeded = (try? await service.editPlaylist(id, title: trimmedTitle, description: description)) != nil && succeeded
		}
		if let session, changesVisibility(of: playlist) {
			succeeded = await session.playlistEditing.setPublic(isPublic, playlistId: id.value) && succeeded
		}

		let keptIds = Set(items.map(\.id))
		let removed = originalItems.filter { !keptIds.contains($0.id) }
		if !removed.isEmpty {
			logger.debug("Remove \(removed.count) items from \(playlist.title)")
			succeeded = (try? await service.removeEntries(removed.map(\.id), from: id)) != nil && succeeded
		}

		let remaining = originalItems.filter { keptIds.contains($0.id) }
		let inOrder = zip(remaining, items).prefix { $0.id == $1.id }.count
		if inOrder < items.count {
			logger.debug("Move \(items.count - inOrder) items in \(playlist.title)")
			succeeded = (try? await service.moveEntriesToEnd(items[inOrder...].map(\.id), in: id)) != nil && succeeded
		}
		return succeeded
	}
}
