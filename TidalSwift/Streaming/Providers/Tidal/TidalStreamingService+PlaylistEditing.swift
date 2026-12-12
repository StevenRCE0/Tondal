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
	
	func removeEntries(_ entries: [MediaPlaylistEntry.ID], from playlist: MediaID) async throws {
		let playlistId = try ownValue(of: playlist, kind: .playlist)
		let wanted = Set(entries)
		let items = try await currentItems(of: playlistId).filter { wanted.contains($0.entryID) }
		guard !items.isEmpty else { return }
		guard await session.playlistEditing.remove(items, from: playlistId) else {
			throw StreamingServiceError.requestFailed
		}
	}
	
	func moveEntry(_ entry: MediaPlaylistEntry.ID, to destination: Int, in playlist: MediaID) async throws {
		let playlistId = try ownValue(of: playlist, kind: .playlist)
		var items = try await currentItems(of: playlistId)
		guard let index = items.firstIndex(where: { $0.entryID == entry }) else {
			throw StreamingServiceError.requestFailed
		}
		let item = items.remove(at: index)
		let before = items.indices.contains(destination) ? items[destination] : nil
		guard await session.playlistEditing.move([item], before: before, in: playlistId) else {
			throw StreamingServiceError.requestFailed
		}
	}
	
	func moveEntriesToEnd(_ entries: [MediaPlaylistEntry.ID], in playlist: MediaID) async throws {
		let playlistId = try ownValue(of: playlist, kind: .playlist)
		let byID = Dictionary(try await currentItems(of: playlistId).map { ($0.entryID, $0) }, uniquingKeysWith: { first, _ in first })
		let items = entries.compactMap { byID[$0] }
		guard !items.isEmpty else { return }
		guard await session.playlistEditing.move(items, before: nil, in: playlistId) else {
			throw StreamingServiceError.requestFailed
		}
	}
	
	/// Entries are found again by their ID, wherever they are by now
	private func currentItems(of playlistId: String) async throws -> [PlaylistItem] {
		try await session.playlistItems(playlistId: playlistId).orThrow()
	}
}
