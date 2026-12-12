import Foundation
@preconcurrency import NeteaseCloudMusicAPI

/// The library is the user's liked songs, the albums and artists they collected, and their own and collected playlists
extension NeteaseStreamingService {
	private static let pageSize = 100
	private static let maxPages = 50

	func libraryArtists() async throws -> [MediaArtist] {
		try await sublist(NeteaseArtist.self) { limit, offset in
			try await client.artistSublist(limit: limit, offset: offset)
		}.map(\.media)
	}

	func libraryAlbums() async throws -> [MediaAlbum] {
		try await sublist(NeteaseAlbum.self) { limit, offset in
			try await client.albumSublist(limit: limit, offset: offset)
		}.map(\.media)
	}

	func libraryTracks() async throws -> [MediaTrack] {
		try await tracks(ids: likedTrackIDs())
	}

	func libraryVideos() async throws -> [MediaVideo] {
		[]
	}

	func libraryPlaylists() async throws -> [MediaPlaylist] {
		let userID = try await requireUserID()
		let answer = try await call(NeteaseUserPlaylistsAnswer.self) {
			try await client.userPlaylist(uid: userID, limit: 1000)
		}
		return (answer.playlist ?? []).map { $0.media(userID: userID) }
	}

	func isInLibrary(_ id: MediaID) async throws -> Bool {
		switch id.kind {
		case .track:
			return try await likedTrackIDs().contains(intValue(of: id, kind: .track))
		case .album:
			return try await libraryAlbums().contains { $0.id == id }
		case .artist:
			return try await libraryArtists().contains { $0.id == id }
		case .playlist:
			return try await libraryPlaylists().contains { $0.id == id }
		case .video, .mix:
			throw StreamingServiceError.foreignID(id)
		}
	}

	func addToLibrary(_ id: MediaID) async throws {
		try await setInLibrary(id, true)
	}

	func removeFromLibrary(_ id: MediaID) async throws {
		try await setInLibrary(id, false)
	}

	private func setInLibrary(_ id: MediaID, _ isIn: Bool) async throws {
		let action: SubAction = isIn ? .sub : .unsub
		switch id.kind {
		case .track:
			let trackID = try intValue(of: id, kind: .track)
			try await call { try await client.like(id: trackID, like: isIn) }
		case .album:
			let albumID = try intValue(of: id, kind: .album)
			try await call { try await client.albumSub(id: albumID, action: action) }
		case .artist:
			let artistID = try intValue(of: id, kind: .artist)
			try await call { try await client.artistSub(id: artistID, action: action) }
		case .playlist:
			let playlistID = try intValue(of: id, kind: .playlist)
			try await call { try await client.playlistSubscribe(id: playlistID, action: action) }
		case .video, .mix:
			throw StreamingServiceError.foreignID(id)
		}
	}

	/// Newest first
	private func likedTrackIDs() async throws -> [Int] {
		let userID = try await requireUserID()
		return try await call(NeteaseLikeListAnswer.self) { try await client.likelist(uid: userID) }.ids ?? []
	}

	private func sublist<Item: Decodable & Sendable>(
		_ type: Item.Type,
		page: (_ limit: Int, _ offset: Int) async throws -> APIResponse
	) async throws -> [Item] {
		var items: [Item] = []
		for index in 0..<Self.maxPages {
			let answer = try await call(NeteaseSublistAnswer<Item>.self) {
				try await page(Self.pageSize, index * Self.pageSize)
			}
			items += answer.data ?? []
			guard answer.hasMore == true else { break }
		}
		return items
	}
}
