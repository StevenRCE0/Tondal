import Foundation

/// Changing the user's own playlists, ``StreamingCapabilities/playlistEditing``.
/// Entries are addressed by the ``MediaPlaylistEntry/id`` that ``StreamingCatalog/playlistItems(_:)`` gave them, as a playlist can hold the same track more than once.
protocol StreamingPlaylistEditing: AnyObject {
	func createPlaylist(title: String, description: String) async throws -> MediaPlaylist
	func editPlaylist(_ id: MediaID, title: String, description: String) async throws
	func deletePlaylist(_ id: MediaID) async throws
	func addTracks(_ trackIDs: [MediaID], to playlist: MediaID, allowDuplicates: Bool) async throws
	func removeEntries(_ entries: [MediaPlaylistEntry.ID], from playlist: MediaID) async throws
	/// Moves the entry so that it ends up at `destination`, counted in the playlist without it
	func moveEntry(_ entry: MediaPlaylistEntry.ID, to destination: Int, in playlist: MediaID) async throws
	/// Moves the entries to the end of the playlist, in their order. By default one by one with ``moveEntry(_:to:in:)``.
	func moveEntriesToEnd(_ entries: [MediaPlaylistEntry.ID], in playlist: MediaID) async throws
}

extension StreamingPlaylistEditing {
	func createPlaylist(title: String, description: String) async throws -> MediaPlaylist {
		throw StreamingServiceError.unsupported(.playlistEditing)
	}
	
	func editPlaylist(_ id: MediaID, title: String, description: String) async throws {
		throw StreamingServiceError.unsupported(.playlistEditing)
	}
	
	func deletePlaylist(_ id: MediaID) async throws {
		throw StreamingServiceError.unsupported(.playlistEditing)
	}
	
	func addTracks(_ trackIDs: [MediaID], to playlist: MediaID, allowDuplicates: Bool) async throws {
		throw StreamingServiceError.unsupported(.playlistEditing)
	}
	
	func removeEntries(_ entries: [MediaPlaylistEntry.ID], from playlist: MediaID) async throws {
		throw StreamingServiceError.unsupported(.playlistEditing)
	}
	
	func moveEntry(_ entry: MediaPlaylistEntry.ID, to destination: Int, in playlist: MediaID) async throws {
		throw StreamingServiceError.unsupported(.playlistEditing)
	}
	
	func moveEntriesToEnd(_ entries: [MediaPlaylistEntry.ID], in playlist: MediaID) async throws {
		for entry in entries {
			try await moveEntry(entry, to: .max, in: playlist)
		}
	}
}
