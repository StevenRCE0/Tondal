import Foundation
import TidalSwiftLib

extension TidalStreamingService {
	func createPlaylist(title: String, description: String) async throws -> MediaPlaylist {
		try await session.playlistEditing.create(title: title, description: description).orThrow().media(userId: session.userId)
	}
	
	func editPlaylist(_ id: MediaID, title: String, description: String) async throws {
		let playlistId = try ownValue(of: id, kind: .playlist)
		guard await session.playlistEditing.edit(playlistId: playlistId, title: title, description: description) else {
			throw StreamingServiceError.requestFailed
		}
	}
	
	func deletePlaylist(_ id: MediaID) async throws {
		let playlistId = try ownValue(of: id, kind: .playlist)
		guard await session.playlistEditing.delete(playlistId: playlistId) else {
			throw StreamingServiceError.requestFailed
		}
	}
	
	/// Tidal adds videos with the same call, as tracks and videos share one number space
	func addTracks(_ trackIDs: [MediaID], to playlist: MediaID, allowDuplicates: Bool) async throws {
		let playlistId = try ownValue(of: playlist, kind: .playlist)
		let ids = try trackIDs.map { id in
			try intValue(of: id, kind: id.kind == .video ? .video : .track)
		}
		guard await session.playlistEditing.addTracks(ids, to: playlistId, duplicate: allowDuplicates) else {
			throw StreamingServiceError.requestFailed
		}
	}
	
	func removeItems(at indices: [Int], from playlist: MediaID) async throws {
		let playlistId = try ownValue(of: playlist, kind: .playlist)
		guard await session.playlistEditing.removeItems(atIndices: indices, from: playlistId) else {
			throw StreamingServiceError.requestFailed
		}
	}
	
	func moveItem(from source: Int, to destination: Int, in playlist: MediaID) async throws {
		let playlistId = try ownValue(of: playlist, kind: .playlist)
		guard await session.playlistEditing.moveItem(fromIndex: source, toIndex: destination, in: playlistId) else {
			throw StreamingServiceError.requestFailed
		}
	}
}
