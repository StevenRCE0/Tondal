import Foundation
@preconcurrency import NeteaseCloudMusicAPI

/// A NetEase playlist holds each track once, so an entry's ID is its track's ID
extension NeteaseStreamingService {
	func createPlaylist(title: String, description: String) async throws -> MediaPlaylist {
		let answer = try await call(NeteaseCreatedPlaylistAnswer.self) { try await client.playlistCreate(name: title) }
		let playlistID = try (answer.playlist?.id ?? answer.id).orThrow()
		if !description.isEmpty {
			try await call { try await client.playlistDescUpdate(id: playlistID, desc: description) }
		}
		return try await playlist(.netease(.playlist, playlistID))
	}

	func editPlaylist(_ id: MediaID, title: String, description: String) async throws {
		let playlistID = try intValue(of: id, kind: .playlist)
		try await call { try await client.playlistNameUpdate(id: playlistID, name: title) }
		try await call { try await client.playlistDescUpdate(id: playlistID, desc: description) }
	}

	func deletePlaylist(_ id: MediaID) async throws {
		let playlistID = try intValue(of: id, kind: .playlist)
		try await call { try await client.playlistDelete(ids: [playlistID]) }
	}

	/// NetEase refuses tracks the playlist has, so those are left out whatever `allowDuplicates` says
	func addTracks(_ trackIDs: [MediaID], to playlist: MediaID, allowDuplicates: Bool) async throws {
		let playlistID = try intValue(of: playlist, kind: .playlist)
		let existing = try await Set(playlistTrackReferences(playlistID).map(\.id))
		var seen: Set<Int> = []
		let ids = try trackIDs
			.map { try intValue(of: $0, kind: .track) }
			.filter { !existing.contains($0) && seen.insert($0).inserted }
		guard !ids.isEmpty else { return }
		try await call { try await client.playlistTrackAdd(pid: playlistID, ids: ids) }
	}

	func removeEntries(_ entries: [MediaPlaylistEntry.ID], from playlist: MediaID) async throws {
		let playlistID = try intValue(of: playlist, kind: .playlist)
		let ids = entries.compactMap { Int($0.value) }
		guard !ids.isEmpty else { return }
		try await call { try await client.playlistTrackDelete(id: playlistID, ids: ids) }
	}

	/// NetEase takes the playlist's whole new order
	func moveEntry(_ entry: MediaPlaylistEntry.ID, to destination: Int, in playlist: MediaID) async throws {
		let playlistID = try intValue(of: playlist, kind: .playlist)
		var ids = try await playlistTrackReferences(playlistID).map(\.id)
		guard let trackID = Int(entry.value), let index = ids.firstIndex(of: trackID) else {
			throw StreamingServiceError.requestFailed
		}
		ids.remove(at: index)
		ids.insert(trackID, at: min(max(destination, 0), ids.count))
		let order = "[" + ids.map(String.init).joined(separator: ",") + "]"
		try await call { try await client.songOrderUpdate(pid: playlistID, ids: order) }
	}
}
