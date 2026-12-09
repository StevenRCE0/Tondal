import Foundation

/// Changing the user's own playlists, ``StreamingCapabilities/playlistEditing``.
/// Entries are addressed by index, as a playlist can hold the same track more than once.
protocol StreamingPlaylistEditing: AnyObject {
	func createPlaylist(title: String, description: String) async throws -> MediaPlaylist
	func editPlaylist(_ id: MediaID, title: String, description: String) async throws
	func deletePlaylist(_ id: MediaID) async throws
	func addTracks(_ trackIDs: [MediaID], to playlist: MediaID, allowDuplicates: Bool) async throws
	func removeItems(at indices: [Int], from playlist: MediaID) async throws
	func moveItem(from source: Int, to destination: Int, in playlist: MediaID) async throws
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
	
	func removeItems(at indices: [Int], from playlist: MediaID) async throws {
		throw StreamingServiceError.unsupported(.playlistEditing)
	}
	
	func moveItem(from source: Int, to destination: Int, in playlist: MediaID) async throws {
		throw StreamingServiceError.unsupported(.playlistEditing)
	}
}
